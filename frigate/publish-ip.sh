#!/bin/bash
# Publish current IP addresses to HiveMQ for remote discovery

BROKER="<MQTT_BROKER_HOST>"
USER="<MQTT_USER>"
PASS="<MQTT_PASSWORD>"
OPTS="-h $BROKER -p 8883 --capath /etc/ssl/certs -u $USER -P $PASS -r"

while true; do
    LAN_IP=$(ip -4 addr show enp2s0 | grep -oP "(?<=inet\s)\d+(\.\d+){3}")
    CAM_IP=$(ip -4 addr show enp3s0 | grep -oP "(?<=inet\s)\d+(\.\d+){3}")
    TS_IP=$(tailscale ip -4 2>/dev/null)

    mosquitto_pub $OPTS -t "up-squared/ip/lan" -m "${LAN_IP:-unknown}"
    mosquitto_pub $OPTS -t "up-squared/ip/camera" -m "${CAM_IP:-192.168.100.1}"
    mosquitto_pub $OPTS -t "up-squared/ip/tailscale" -m "${TS_IP:-unknown}"
    mosquitto_pub $OPTS -t "up-squared/ip/updated" -m "$(date)"

    echo "$(date) - Published IPs: lan=$LAN_IP cam=$CAM_IP ts=$TS_IP"
    sleep 300
done
