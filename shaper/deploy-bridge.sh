#!/usr/bin/env bash
# Convert this box to the transparent bridge shaper and apply.
#
#   RUN OVER TAILSCALE, as root with -E:   sudo -E bash ~/shaper/deploy-bridge.sh
#
# netplan apply tears down enp2s0's 172.24 LAN address, so a LAN SSH session
# would be cut mid-run. The guard below refuses to proceed on the LAN link.
set -euo pipefail

srv_ip=$(awk '{print $3}' <<<"${SSH_CONNECTION:-}")
if [[ "$srv_ip" == 172.24.* ]]; then
  echo "REFUSING: connected via the LAN ($srv_ip), which this will tear down."
  echo "Reconnect over Tailscale and re-run:  ssh <user>@100.71.169.34"
  exit 1
fi

SRC=${1:-$HOME/shaper}   # dir holding 50-bridge.yaml, cake-qdisc.sh, cake-qdisc.service

# 1. Stop cloud-init regenerating the enp2s0 netplan on reboot
echo 'network: {config: disabled}' > /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg

# 2. Swap netplan to the bridge
rm -f /etc/netplan/50-cloud-init.yaml /etc/netplan/60-enp3s0.yaml
install -m 600 "$SRC/50-bridge.yaml" /etc/netplan/50-bridge.yaml

# 3. CAKE qdisc setup + boot unit
mkdir -p /opt/shaper
install -m 755 "$SRC/cake-qdisc.sh"      /opt/shaper/cake-qdisc.sh
install -m 644 "$SRC/cake-qdisc.service" /etc/systemd/system/cake-qdisc.service
systemctl daemon-reload
systemctl enable cake-qdisc

# 4. Apply the bridge, then set the initial qdiscs
netplan generate
netplan apply
sleep 2
/opt/shaper/cake-qdisc.sh && echo "cake qdiscs set"

echo "=== br0 ==="
ip -br addr show br0 || true
echo "Done. If still cabled to the LAN, br0 will hold a 172.24 lease until you"
echo "re-cable inline (then it takes a 192.168.1.x lease from Starlink)."
