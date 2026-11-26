#!/bin/bash
# Install the (deprecated) Wyoming satellite + local openWakeWord on Raspberry Pi OS / Debian.
# Must run as root (sudo). Idempotent: safe to re-run (also used to change devices / wake word).
#
# Environment:
#   SAT_USER     user that runs the services     (default: $SUDO_USER)
#   MIC_DEVICE   ALSA capture device  (REQUIRED, use the stable form plughw:CARD=<name>,DEV=0)
#   SND_DEVICE   ALSA playback device (REQUIRED, same form)
#   WAKE_WORD    okay_nabu | hey_jarvis | alexa | hey_mycroft | hey_rhasspy  (default: okay_nabu)
#   SAT_NAME     name shown in Home Assistant     (default: hostname)
#   DISABLE_LVA=1  stop+disable linux-voice-assistant if present (default 1)
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo"; exit 1; }
U="${SAT_USER:-${SUDO_USER:-}}"; [ -n "$U" ] && [ "$U" != root ] || { echo "Set SAT_USER (non-root user)"; exit 1; }
: "${MIC_DEVICE:?set MIC_DEVICE, e.g. plughw:CARD=Device,DEV=0}"
: "${SND_DEVICE:?set SND_DEVICE, e.g. plughw:CARD=Device,DEV=0}"
WAKE_WORD="${WAKE_WORD:-okay_nabu}"; SAT_NAME="${SAT_NAME:-$(hostname)}"
HOME_U=$(getent passwd "$U" | cut -d: -f6)
SAT="$HOME_U/wyoming-satellite"; OWW="$HOME_U/wyoming-openwakeword"
LOG="$HOME_U/install-wyoming.log"
exec > >(tee "$LOG") 2>&1
step() { echo; echo "== $*"; }

step "1/5 Packages"
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git python3-venv python3-dev alsa-utils build-essential
usermod -aG audio "$U"

step "2/5 Source + Python environments"
for pair in "$SAT|https://github.com/rhasspy/wyoming-satellite.git" "$OWW|https://github.com/rhasspy/wyoming-openwakeword.git"; do
  dir="${pair%%|*}"; url="${pair##*|}"
  [ -d "$dir/.git" ] || sudo -u "$U" git clone -q "$url" "$dir"
  sudo -u "$U" bash -c "cd '$dir' && script/setup"
done

step "3/5 Disable Linux Voice Assistant (if present)"
if [ "${DISABLE_LVA:-1}" = "1" ] && systemctl list-unit-files linux-voice-assistant.service >/dev/null 2>&1; then
  systemctl disable --now linux-voice-assistant 2>/dev/null && echo "disabled linux-voice-assistant" || true
fi

step "4/5 systemd services"
cat > /etc/systemd/system/wyoming-openwakeword.service <<UNIT
[Unit]
Description=Wyoming openWakeWord
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$U
ExecStart=$OWW/.venv/bin/python3 -m wyoming_openwakeword --uri tcp://127.0.0.1:10400 --preload-model $WAKE_WORD
WorkingDirectory=$OWW
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT

cat > /etc/systemd/system/wyoming-satellite.service <<UNIT
[Unit]
Description=Wyoming Satellite
Wants=wyoming-openwakeword.service
After=wyoming-openwakeword.service network-online.target

[Service]
Type=simple
User=$U
ExecStart=$SAT/.venv/bin/python3 -m wyoming_satellite --name '$SAT_NAME' --uri tcp://0.0.0.0:10700 --mic-command 'arecord -D $MIC_DEVICE -r 16000 -c 1 -f S16_LE -t raw' --snd-command 'aplay -D $SND_DEVICE -r 22050 -c 1 -f S16_LE -t raw' --wake-uri tcp://127.0.0.1:10400 --wake-word-name $WAKE_WORD
WorkingDirectory=$SAT
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT

step "5/5 Start"
alsactl store 2>/dev/null || true
systemctl daemon-reload
systemctl enable wyoming-openwakeword wyoming-satellite
systemctl restart wyoming-openwakeword
sleep 3
systemctl restart wyoming-satellite
sleep 6
journalctl -u wyoming-satellite --since "-8s" --no-pager | grep -v "Recording raw" | tail -5 || true
echo
echo "DONE. Satellite listens on tcp://<pi-ip>:10700 (add it in HA with the Wyoming Protocol integration)."
echo "Log: $LOG"
