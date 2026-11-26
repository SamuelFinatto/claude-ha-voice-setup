# Phase 1: Raspberry Pi on the network with SSH

## Hardware notes
- Pi 3B/3B+ (1 GB) works for both satellites. LVA's install compiles some parts and takes a few minutes. Pi 4/5 is faster. Pi Zero 2 W works but is slow to install.
- Wired Ethernet is more reliable than Wi-Fi for audio streaming, but Wi-Fi is fine.
- Boot from SD card or USB SSD. Use a good power supply: undervoltage causes USB audio dropouts. Check with `vcgencmd get_throttled`, which should print `throttled=0x0`.

## Fresh install with Raspberry Pi Imager (user does this)

Print the user's public key first: `cat ~/.ssh/id_ed25519.pub` (public, safe to show).

Steps for the user:
1. Install Raspberry Pi Imager (https://www.raspberrypi.com/software/) on their computer.
2. Device: their Pi model. OS: **Raspberry Pi OS (other) → Raspberry Pi OS Lite (64-bit)**. Storage: the SD card / SSD.
3. When asked to apply OS customisation, choose **Edit settings**:
   - General: hostname (suggest `voice-pi`), username + password (remember the password, sudo may ask for it), Wi-Fi SSID/password + country (skip if Ethernet), locale/timezone.
   - Services: **Enable SSH → Allow public-key authentication only** → paste the public key you printed.
4. Write, put the card in the Pi, plug in the USB mic/speaker, power on, wait ~2 minutes (first boot resizes the filesystem and reboots).

## Find the Pi

Try in order (stop at the first hit):
```bash
ping -c1 -W2 voice-pi.local                      # mDNS (hostname chosen in Imager)
getent hosts voice-pi.local
avahi-resolve -n voice-pi.local 2>/dev/null       # Linux with avahi
ip neigh | grep -iE 'b8:27:eb|dc:a6:32|e4:5f:01|d8:3a:dd|2c:cf:67|88:a2:9e'   # Raspberry Pi MAC prefixes
arp -a | grep -iE 'b8:27:eb|dc:a6:32|e4:5f:01|d8:3a:dd|2c:cf:67|88:a2:9e'     # macOS / Windows (WSL)
```
If nothing is found: ask before scanning the LAN, then (if nmap exists) `nmap -sn <subnet>/24` and repeat the neighbour lookup. Or ask the user to read the IP from their router's DHCP client list.

## SSH access
```bash
ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new USER@HOST 'hostname; uname -m; grep PRETTY /etc/os-release; tr -d "\0" </proc/device-tree/model; echo; sudo -n true && echo SUDO_NOPASSWD || echo SUDO_NEEDS_PASSWORD'
```
- `Permission denied (publickey,password)` → the key is not installed. The user runs in **their own terminal** (it asks the password once): `ssh-copy-id USER@HOST`.
- `Host key verification failed` (Pi re-flashed with the same IP/name) → `ssh-keygen -R HOST` and retry (tell the user why).
- Save `pi_host`, `pi_user`, `pi_model` to the state file.

## sudo strategy

Check: `ssh USER@HOST 'sudo -n true'`. If that fails, offer the user two options:

**(a) Temporary passwordless sudo (least work, recommended).** The user runs this once in their own terminal:
```bash
ssh -t USER@HOST 'echo "$USER ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/099-ha-voice-setup >/dev/null && sudo chmod 440 /etc/sudoers.d/099-ha-voice-setup && sudo visudo -cf /etc/sudoers.d/099-ha-voice-setup'
```
At the end of the setup (Phase 9) remove it yourself and verify:
```bash
ssh USER@HOST 'sudo rm -f /etc/sudoers.d/099-ha-voice-setup; sudo -k; sudo -n true 2>/dev/null && echo STILL_NOPASSWD || echo REMOVED'
```
(If the user already had passwordless sudo, e.g. older Raspberry Pi OS images with `010_pi-nopasswd`, `STILL_NOPASSWD` is expected. Do not touch other files.)

**(b) User runs each root script.** You `scp` the script to the Pi and the user runs in their own terminal:
`ssh -t USER@HOST 'sudo ~/<script>.sh'`, then pastes the output or just tells you it finished (you read the log file the scripts write).

Running scripts as root yourself (when passwordless):
```bash
scp ${CLAUDE_SKILL_DIR}/scripts/pi/install_lva.sh USER@HOST:~/
ssh USER@HOST 'sudo -n env WAKE_MODEL=hey_jarvis CLIENT_NAME="Voice Pi" bash ~/install_lva.sh'
```
Long installs: run them with a generous timeout (10 min) or in the background and poll the log file (`~/install-lva.log`).

## Updates
Optional but recommended on a fresh OS (with consent, takes several minutes): `sudo apt-get update && sudo apt-get -y full-upgrade` then reboot.

## Stable IP
Recommend a DHCP reservation in the router for the Pi's MAC (`cat /sys/class/net/eth0/address` or `wlan0`). The HA integrations store the IP.
