# UP Squared Pro — Shop Door Controller / Frigate NVR

AAEON UP Squared (UP-APL01, x86-64 Apollo Lake) running Frigate NVR with Coral M.2 AI accelerator, direct-wired Reolink camera, audio alert system, and Twingate tunnel for remote access.

> **2026-07 update**: this box has been repurposed as the Home Assistant server
> for Rick's place (see the lora-gate repo) — Frigate and Twingate are removed,
> HA runs from `~/homeassistant/docker-compose.yml`. The Frigate/camera/audio
> sections below are historical.

> **2026-10 update**: repurposed again — Rick's HA moved to an HA Green and this
> box is now the **Starlink bridge shaper** (CAKE + cake-autorate between Starlink
> and the R7000, so the R7000 can run QoS-off at full speed). See
> [SHAPER.md](SHAPER.md) for the runbook; HA stopped with auto-start disabled
> (config preserved at `~/homeassistant/config`). The HA/Frigate/camera sections
> below are historical.

## Hardware

- AAEON UP Squared UP-APL01 (Pentium N4200 quad-core, 8 GB RAM, 64 GB eMMC, 2x GbE, 3x USB, 2x HDMI, 40-pin GPIO)
- Seeed Studio Coral M.2 A+E Key (Google Edge TPU) — in M.2 slot (replaced Intel 9260 WiFi)
- Reolink RLC-520A (PoE turret camera, fixed mount, no PTZ)
- onn USB-A audio adapter (Conexant chipset) — $5 Walmart
- PAM8403 Class D amp board
- Nest Protect speaker (7.2 ohm, salvaged)
- Ethernet: enp2s0 (LAN/Starlink), enp3s0 (direct to camera)

## Reproduce from Scratch

### 1. OS Install

Flash Ubuntu Server 24.04 LTS (amd64) to USB. Boot UP Squared Pro, install with OpenSSH enabled.

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y build-essential curl wget git vim rcs htop net-tools \
  mosquitto mosquitto-clients nodejs npm ffmpeg alsa-utils espeak dnsmasq nginx
```

### 2. sudo NOPASSWD

```bash
sudo update-alternatives --set editor /usr/bin/vim.basic
sudo visudo
# Add at bottom: caseman ALL=(ALL) NOPASSWD: ALL
```

### 3. Coral M.2 Driver

The Google apt package (`gasket-dkms`) is too old for kernel 6.8+. Build from source:

```bash
cd /tmp
git clone https://github.com/google/gasket-driver.git
sudo cp -r gasket-driver/src /usr/src/gasket-1.0

sudo tee /usr/src/gasket-1.0/dkms.conf > /dev/null << 'EOF'
PACKAGE_NAME="gasket"
PACKAGE_VERSION="1.0"
BUILT_MODULE_NAME[0]="gasket"
BUILT_MODULE_NAME[1]="apex"
DEST_MODULE_LOCATION[0]="/kernel/drivers/staging/gasket"
DEST_MODULE_LOCATION[1]="/kernel/drivers/staging/gasket"
AUTOINSTALL="yes"
MAKE[0]="make -C /lib/modules/${kernelver}/build M=${dkms_tree}/${PACKAGE_NAME}/${PACKAGE_VERSION}/build modules"
CLEAN="make -C /lib/modules/${kernelver}/build M=${dkms_tree}/${PACKAGE_NAME}/${PACKAGE_VERSION}/build clean"
EOF

sudo dkms add gasket/1.0
sudo dkms build gasket/1.0
sudo dkms install gasket/1.0
sudo modprobe gasket && sudo modprobe apex
```

Verify: `ls /dev/apex_0` and `lspci | grep Coral`

### 4. Camera Network (enp3s0)

Copy `etc/netplan/60-camera.yaml` to `/etc/netplan/`:

```bash
sudo cp etc/netplan/60-camera.yaml /etc/netplan/60-camera.yaml
sudo chmod 600 /etc/netplan/60-camera.yaml
sudo netplan apply
```

Copy `etc/dnsmasq.d/camera.conf` to `/etc/dnsmasq.d/`:

```bash
sudo cp etc/dnsmasq.d/camera.conf /etc/dnsmasq.d/camera.conf
sudo systemctl restart dnsmasq
```

Camera gets `192.168.100.2` via DHCP static lease (MAC `ec:71:db:c7:66:a3`).

### 5. Camera Setup (Reolink RLC-520A)

Connect camera to your main network first for initial setup via Reolink app:

1. Set admin password
2. Enable RTSP (port 554)
3. Enable ONVIF (port 8084)
4. Enable HTTPS
5. Enable Audio recording
6. Set to DHCP (dnsmasq handles the static lease)

Then move the Ethernet cable to `enp3s0` on the UP Squared.

Test RTSP: `ffmpeg -rtsp_transport tcp -i 'rtsp://admin:YOURPASS@192.168.100.2:554/h264Preview_01_sub' -t 5 -c copy /tmp/test.mp4`

### 6. Docker

```bash
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER
```

### 7. Frigate

```bash
mkdir -p ~/frigate/config ~/frigate/storage
cp frigate/docker-compose.yml ~/frigate/
cp frigate/config/config.yml ~/frigate/config/
```

Edit `~/frigate/docker-compose.yml` — set `FRIGATE_RTSP_PASSWORD` to your camera password.

If password contains special chars (like `#`), the env var approach handles it — the config uses `{FRIGATE_RTSP_PASSWORD}` in RTSP URLs.

```bash
cd ~/frigate && sudo docker compose up -d
```

Frigate UI: `http://<ip>:5000`

Expected inference speed with Coral M.2: ~13ms.

### 7a. VA-API Hardware Acceleration (Intel GPU)

The Intel HD Graphics 505 (Apollo Lake) supports VA-API H264 decode, offloading ffmpeg from CPU (~30%) to GPU (~16%). Requires the `i965` driver (not the newer `iHD` — Apollo Lake is too old).

```bash
sudo apt install -y vainfo i965-va-driver
sudo chmod 666 /dev/dri/renderD128
LIBVA_DRIVER_NAME=i965 vainfo --display drm --device /dev/dri/renderD128
```

Should show `VAProfileH264High: VAEntrypointVLD` in the output.

The docker-compose mounts `/dev/dri` and sets `LIBVA_DRIVER_NAME=i965`. The Frigate config uses `ffmpeg: hwaccel_args: preset-vaapi` at the global level.

### 8. Audio System

Copy ALSA config:

```bash
sudo cp etc/alsa/asound.conf /etc/asound.conf
```

This references the USB audio card by name (`"AUDIO"`) so it survives card number changes across reboots.

Set volume to 80%:

```bash
amixer set Speaker 80%
sudo alsactl store
```

Test:

```bash
espeak -a 200 -p 30 -s 100 'ROSIE! NO!' --stdout | aplay
```

**PAM8403 wiring**: Use ONE channel only (L+ and L- to speaker). Do NOT bridge L and R outputs — they are differential, bridging shorts the amp and causes overheating.

### 9. Twingate Connector

```bash
cp frigate/.env.twingate.template ~/frigate/.env.twingate
# Edit and fill in tokens from Twingate admin:
# Network > Remote Networks > farmland > Connector > Docker
```

The connector runs in Docker with `network_mode: host`. It does NOT touch host DNS/routing (unlike the native Twingate client, which hijacks everything — do not use).

Add a Twingate resource pointing to the UP Squared's LAN IP (not `127.0.0.1` — loopback doesn't work through the connector).

### 10. Nginx Reverse Proxy

```bash
sudo cp etc/nginx/sites-available/frigate /etc/nginx/sites-available/frigate
sudo ln -sf /etc/nginx/sites-available/frigate /etc/nginx/sites-enabled/frigate
sudo rm -f /etc/nginx/sites-enabled/default
```

For HTTPS, generate certs and place at:
- `/etc/nginx/ssl/frigate.machfour.com.2026.pem`
- `/etc/nginx/ssl/frigate.machfour.com.2026.key`

```bash
sudo nginx -t && sudo systemctl restart nginx
```

### 11. Add /etc/hosts entry

```bash
echo '127.0.0.1 up-squared.infrastructure' | sudo tee -a /etc/hosts
```

### 12. Tailscale (machine-to-machine mesh VPN)

Used for HA ↔ Frigate communication. Twingate is for user access (phone/browser), Tailscale is for server-to-server.

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up --auth-key=<your-auth-key>
```

Generate auth keys with tags (disables key expiry) at `https://login.tailscale.com/admin/settings/keys`.

HA's Frigate integration URL: `http://<tailscale-ip>:5000`

### 13. Rosie Alert (dog detection → audio)

```bash
cp frigate/rosie-alert.sh ~/frigate/
chmod +x ~/frigate/rosie-alert.sh
# Edit rosie-alert.sh — fill in MQTT broker, user, password
sudo cp etc/systemd/rosie-alert.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now rosie-alert
```

Listens for `frigate/reolink/person` and `frigate/reolink/dog` MQTT topics. Plays espeak alert with 30-second cooldown between triggers.

### 14. IP Publishing to HiveMQ

Publishes LAN (br0) and Tailscale IPs to HiveMQ every 5 minutes with retained messages. Useful for finding the box when Starlink changes the IP.

```bash
cp frigate/publish-ip.sh ~/frigate/
chmod +x ~/frigate/publish-ip.sh
# Edit publish-ip.sh — fill in MQTT broker, user, password
sudo cp etc/systemd/publish-ip.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now publish-ip
```

Topics (retained): `up-squared/ip/lan` (br0), `up-squared/ip/tailscale`, `up-squared/ip/updated`

### 15. dnsmasq boot fix

dnsmasq can start before the network interface is up. Fix with a drop-in:

```bash
sudo mkdir -p /etc/systemd/system/dnsmasq.service.d
sudo cp etc/systemd/dnsmasq.service.d/wait-for-network.conf /etc/systemd/system/dnsmasq.service.d/
sudo systemctl daemon-reload
```

## File Layout

```
~/frigate/
  docker-compose.yml      # Frigate + Twingate connector
  .env.twingate            # Twingate connector tokens (not in git)
  config/config.yml        # Frigate config (MQTT creds need filling in)
  rosie-alert.sh           # Dog/person detection audio alert script
  publish-ip.sh            # Publishes IPs to HiveMQ every 5 min
  storage/                 # Frigate recordings (not in git)

/etc/netplan/60-camera.yaml                          # enp3s0 static IP for camera link
/etc/dnsmasq.d/camera.conf                           # DHCP static lease for camera
/etc/dnsmasq.d/ (systemd drop-in)                    # Wait for network on boot
/etc/nginx/sites-available/frigate                    # Reverse proxy + SSL
/etc/asound.conf                                     # ALSA default to USB audio card
/etc/systemd/system/rosie-alert.service              # Audio alert systemd service
/etc/systemd/system/publish-ip.service               # IP publishing service
/etc/systemd/system/dnsmasq.service.d/wait-for-network.conf
```

## Gotchas

- **Coral driver**: Google's `gasket-dkms` apt package fails on kernel 6.8+. Build from github source.
- **Frigate requires cameras**: Config must have at least one camera or the web UI returns 400 on every save.
- **RTSP password with `#`**: Use `FRIGATE_RTSP_PASSWORD` env var, not inline URL encoding.
- **PAM8403 outputs are differential**: L+/L- and R+/R- are all active. Never bridge L and R together.
- **ALSA card numbering**: Cards shuffle across reboots. Use card name `"AUDIO"` in asound.conf.
- **Twingate native client**: Hijacks all host networking on Linux. Use the Docker connector instead.
- **Twingate loopback**: `127.0.0.1` as a resource address doesn't work. Use the actual LAN IP.
- **Camera factory reset**: Hold reset while powering on, 10 seconds. Disconnect ALL power sources (PoE + 12V).
- **VA-API driver**: Apollo Lake uses `i965`, not `iHD`. Set `LIBVA_DRIVER_NAME=i965` in docker-compose environment.
- **dnsmasq boot order**: Starts before network interface is ready. Needs `After=network-online.target` drop-in.
- **MQTT broker**: Frigate publishes to HiveMQ Cloud (TLS, port 8883). Rosie-alert script also subscribes there. Both need credentials filled in.
