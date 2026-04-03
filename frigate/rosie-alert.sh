#!/bin/bash
# Listen for Frigate object count via MQTT and play audio alert

COOLDOWN=30
LAST_ALERT=0
BROKER="<MQTT_BROKER_HOST>"

mosquitto_sub -h "$BROKER" -p 8883 --capath /etc/ssl/certs -u "<MQTT_USER>" -P "<MQTT_PASSWORD>" -v -t "frigate/reolink/person" -t "frigate/reolink/dog" | while read -r topic payload; do
    COUNT="$payload"
    if [ "$COUNT" != "0" ] && [ -n "$COUNT" ]; then
        NOW=$(date +%s)
        ELAPSED=$((NOW - LAST_ALERT))
        LABEL=${topic##*/}

        if [ $ELAPSED -ge $COOLDOWN ]; then
            LAST_ALERT=$NOW
            echo "$(date) - $LABEL DETECTED (count: $COUNT)! Playing alert..."
            espeak -a 200 -p 30 -s 100 "ROSIE! NO!" --stdout | aplay 2>/dev/null
        else
            echo "$(date) - $LABEL detected but cooldown ($ELAPSED/$COOLDOWN sec)"
        fi
    fi
done
