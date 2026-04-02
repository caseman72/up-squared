# UP Squared Pro — Shop Door Controller Setup

## Hardware
- AAEON UP Squared Pro (x86-64, Intel)
- Intel Wireless-AC 9260 (Wi-Fi + BT 5.0)
- 2x Ethernet, 3x USB, 2x HDMI, SATA port
- 40-pin HAT-compatible GPIO header (same pinout as Raspberry Pi)
- Storage: check BIOS for onboard eMMC; otherwise use SATA 2.5" drive

## Goal
Here's what I want to do (had to think it out):
- I have starlink mini + solor + lipo3 batteries - portable
- I can buy a Reolink Camera - it has the best feeds - we'll get the Network Chuck transcripts for you
- We'll set it up as a "trail cam" on the edge of my property - we may need to use twingate or some tunnel to get the feed local to farmland
- We are monitoring for my dog leaving the property - she's fast! - so hopefully Frigate can keep up
- Bring it all into HA

## Steps

### Phase 1: OS Install (in progress)
- [x] Download Ubuntu Server 24.04 LTS (amd64) from ubuntu.com/download/server
- [x] Flash ISO to USB with Balena Etcher
- [x] Boot UP Squared Pro: monitor + keyboard, DEL/F2 for BIOS
- [x] In BIOS: confirm storage (eMMC or SATA), set USB as first boot device
- [x] Install Ubuntu Server — enable OpenSSH, set hostname (e.g. `up-shop`)
- [x] Connect via Ethernet for initial setup
- [x] First boot: `sudo apt update && sudo apt upgrade -y`
- [x] Set static IP on farmland
- [x] Install Mosquitto
- [x] Ethernet works
- [x] Buy Reolink camera
- [ ] Configure Wi-Fi (Intel 9260)
- [ ] Consider Twingate/tunnel if cannot reach farmland (we can't)


### Phase 2: Frigate install + Reolink camera
- [ ] install Frigate
- [ ] setup Frigate
- [ ] hookup to Camera
- [ ] train it to find Rosie (dog)
- [ ] tunnel via Twingate from Starlink

### Phase 3: remote control beep
- [ ] I have a speaker from the nest - protect - we can use it for a beep (Rosie is trained to return on beep)
- [ ] we may us the remote control philosophy to beep her collar vi GPIO


## Notes
- The UP Squared Pro is x86-64 so standard Ubuntu Server ISO works (not a Pi image)
- Monitor + keyboard only needed for Phase 1; headless via SSH after that
