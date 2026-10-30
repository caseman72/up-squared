# cake-autorate overrides for the Starlink bridge shaper.
# Merge these keys into cake-autorate's config.primary.sh; leave the rest default.

dl_if=enp3s0    # download shaped here (egress toward R7000/LAN)
ul_if=enp2s0    # upload shaped here (egress toward Starlink)

# Starlink swings ~70-400 down / ~10-40 up; let the controller range widely (kbit).
min_dl_shaper_rate_kbps=50000
base_dl_shaper_rate_kbps=300000
max_dl_shaper_rate_kbps=420000

min_ul_shaper_rate_kbps=5000
base_ul_shaper_rate_kbps=25000
max_ul_shaper_rate_kbps=35000
