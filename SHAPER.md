# UP Squared — Starlink Bridge Shaper (2026-10)

Repurposed again after Rick's HA moved to an HA Green. The box is set up as a
transparent bridge between Starlink and the R7000, running CAKE +
[cake-autorate](https://github.com/lynxthecat/cake-autorate). Bridge + qdiscs are
staged and reboot-tested (2026-10-30); cake-autorate is installed and configured
but left disabled — enabling it and the physical cut-in are the remaining steps.

## Why

The R7000 (DD-WRT, Broadcom) only routes ~400 Mb/s with CTF hardware NAT, and
CTF is off whenever QoS is on. With QoS on it fell to ~220 down (software
routing); the 22000 kbps uplink setting pinned upload at ~20. Moving shaping to
this box lets the R7000 run QoS-off (CTF on, full speed) while the UP2 handles
bufferbloat, and cake-autorate tracks Starlink's variable rate instead of a
fixed cap.

## Architecture

```
Starlink (192.168.1.1) --> enp2s0 [ br0 + CAKE ] enp3s0 --> R7000 WAN (192.168.1.x)
```

- Pure L2; no new NAT layer. R7000 keeps DHCP/DNS/leases for 172.24.1.0/24.
- br0 takes a 192.168.1.x lease for its own egress. Manage over Tailscale (the
  bridge is upstream of the R7000 NAT, so not directly reachable from the LAN).
- Download shaped on enp3s0 egress, upload on enp2s0 egress (no IFB needed).
- Limitation: the bridge sees all LAN traffic as the R7000's single WAN IP, so
  CAKE does per-flow fairness, not per-host. Fine for bufferbloat control.

## Prep (bench, no downtime) — scripted in `deploy-bridge.sh`

`deploy-bridge.sh` does the whole swap. Run it over Tailscale, as root with `-E`
(its guard refuses to run over the 172.24 LAN link, which the apply would cut):

```bash
sudo -E bash ~/shaper/deploy-bridge.sh ~/shaper
```

It: disables cloud-init's network regen; removes the stock netplan
(`50-cloud-init.yaml`, `60-enp3s0.yaml`) and installs `50-bridge.yaml`; installs
`/opt/shaper/cake-qdisc.sh` + the `cake-qdisc` boot unit (enabled); runs
`netplan apply`; then sets the initial CAKE qdiscs. Safe to run while still on the
LAN — `br0` just holds a 172.24 lease until you re-cable inline.

Notes:
- **dnsmasq** is already disabled on this box (only a README in `dnsmasq.d`) — nothing to do.
- **cake-autorate** is installed and configured but **left disabled** — it's only
  meaningful once inline (it shapes traffic through the box and measures the live
  Starlink path), so it's enabled at cut-in, not before. The static CAKE qdiscs
  shape at a fixed rate until then. See the cake-autorate section below.

## cake-autorate (installed, disabled until cut-in)

Not an apt package — hand-installed on Ubuntu (upstream is OpenWRT-first):

```bash
sudo apt-get install -y fping
sudo git clone https://github.com/lynxthecat/cake-autorate /opt/cake-autorate   # scripts
sudo mkdir -p /etc/cake-autorate                                                # config dir
```

Config lives at `/etc/cake-autorate/config.enp2s0.sh` (copied from the repo's
`config.primary.sh`, then edited). Our settings — note cake-autorate uses `_kbps`,
not `_kbits`:

```
dl_if=enp3s0        # download = egress toward R7000/LAN
ul_if=enp2s0        # upload   = egress toward Starlink
min_dl_shaper_rate_kbps=50000   base_dl_shaper_rate_kbps=300000   max_dl_shaper_rate_kbps=420000
min_ul_shaper_rate_kbps=5000    base_ul_shaper_rate_kbps=25000    max_ul_shaper_rate_kbps=35000
```

Service: the stock `cake-autorate@.service` copied to `/etc/systemd/system/`. Its
template `BindsTo` a device named after the instance, so the instance is the
**interface** `enp2s0` (not the generic `primary`, which has no matching device) —
hence the config file is `config.enp2s0.sh`. Currently `disabled`; enabled at cut-in.

**Start ordering:** cake-autorate only `tc qdisc change`s an *existing* cake qdisc —
it never creates one — so it must start after `cake-qdisc.service` has set them, or
its early rate changes fail silently until the qdiscs appear. A drop-in enforces it
(`shaper/cake-autorate-after-cake-qdisc.conf` →
`/etc/systemd/system/cake-autorate@.service.d/after-cake-qdisc.conf`):

```ini
[Unit]
After=cake-qdisc.service
Wants=cake-qdisc.service
```

## Cut-in (maintenance window — drops internet ~2-3 min)

With the bridge pre-staged (above), the window is just:

1. Re-cable: Starlink -> `enp2s0` (bottom), `enp3s0` (top) -> R7000 WAN
   (known-good gigabit patch).
2. Disable R7000 QoS + reboot it (restores CTF hardware NAT), over SSH:
   ```bash
   ssh dd-wrt 'nvram set wshaper_enable=0 && nvram commit && reboot'
   ```
   (R7000 SSH is on port 24024, RSA key only — see the `dd-wrt` ~/.ssh/config block.)
3. Verify on the UP2 over Tailscale (`br0` now holds a 192.168.1.x lease):
   ```bash
   bridge link                      # both members forwarding
   tc -s qdisc show dev enp3s0      # cake present
   tc -s qdisc show dev enp2s0
   ```
4. Enable cake-autorate (adaptive rate tracking takes over from the static qdiscs):
   ```bash
   sudo systemctl enable --now cake-autorate@enp2s0
   journalctl -u cake-autorate@enp2s0 -f    # watch it learn the baseline and slew the rate
   ```

## Verify

- mvpro live speedtest:
  `curl -s --max-time 120 localhost:9798/metrics | grep ^speedtest_`
  — expect download well past 222, upload past 20.
- Ping under a saturated upload stays sub-40 ms (same bench as 2026-10-20).
- CPU headroom: `mpstat -P ALL 2` during a saturated download; if one core
  pegs at 100%, lower `max_dl_shaper_rate_kbps`.
- Overhead: the qdiscs use CAKE's `ethernet` keyword (overhead 38, mpu 84). Starlink's
  true framing overhead is uncertain; to tune, measure effective throughput and adjust
  the keyword in `cake-qdisc.sh` (e.g. `docsis` = overhead 18 mpu 64).

## Rollback

Full rollback: unplug the UP2 and reconnect Starlink -> R7000 WAN directly.
Optionally re-enable R7000 QoS for interim AQM (`ssh dd-wrt 'nvram set
wshaper_enable=1 && nvram commit'`) — capped, but bufferbloat-protected.

Fall back to static shaping (box stays inline): stopping cake-autorate leaves the
qdiscs at its last rate (as low as the 50 Mbit floor), so restart `cake-qdisc` to
reset them to 300/25:
```bash
sudo systemctl stop cake-autorate@enp2s0
sudo systemctl restart cake-qdisc
```
