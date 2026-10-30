#!/usr/bin/env bash
# Initial CAKE qdiscs on the bridge members. cake-autorate adjusts the
# bandwidth live afterward; these are just starting points.
#   Download = egress toward the R7000/LAN -> enp3s0
#   Upload   = egress toward Starlink      -> enp2s0
set -e
# `ethernet` = overhead 38, mpu 84, noatm — accounts for L2 framing (better than
# raw 0). Starlink's true overhead is uncertain; tunable (e.g. `docsis` = 18/mpu64).
tc qdisc replace dev enp3s0 root cake bandwidth 300Mbit besteffort ethernet
tc qdisc replace dev enp2s0 root cake bandwidth 25Mbit besteffort ethernet
