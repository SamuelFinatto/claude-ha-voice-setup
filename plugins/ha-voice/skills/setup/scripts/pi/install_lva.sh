#!/bin/bash
# Install Linux Voice Assistant (OHF-Voice/linux-voice-assistant) bare metal on Raspberry Pi OS / Debian.
# Must run as root (sudo). Idempotent: safe to re-run.
#
# Environment (all optional):
#   LVA_USER      user that runs LVA and PipeWire   (default: $SUDO_USER)
#   LVA_VERSION   git tag to install                 (default: latest GitHub release)
#   WAKE_MODEL    wake word for slot 1               (default: okay_nabu; e.g. hey_jarvis, alexa)
#   CLIENT_NAME   name shown in Home Assistant       (default: hostname)
#   DISABLE_WYOMING=1  stop+disable wyoming-satellite / wyoming-openwakeword if present (default 1)
#
# After it finishes: reboot (group membership + PipeWire user session).
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo"; exit 1; }
U="${LVA_USER:-${SUDO_USER:-}}"; [ -n "$U" ] && [ "$U" != root ] || { echo "Set LVA_USER (non-root user)"; exit 1; }
UID_=$(id -u "$U"); HOME_U=$(getent passwd "$U" | cut -d: -f6); D="$HOME_U/linux-voice-assistant"
WAKE_MODEL="${WAKE_MODEL:-okay_nabu}"; CLIENT_NAME="${CLIENT_NAME:-$(hostname)}"
LOG="$HOME_U/install-lva.log"
exec > >(tee "$LOG") 2>&1

step() { echo; echo "== $*"; }

step "1/6 Packages"
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  avahi-utils pulseaudio-utils alsa-utils build-essential libmpv-dev libasound2-plugins \
  ca-certificates iproute2 procps git jq curl python3-venv python3-dev \
  pipewire wireplumber pipewire-audio-client-libraries pipewire-audio pipewire-pulse pipewire-alsa pipewire-bin

if [ -z "${LVA_VERSION:-}" ]; then
  LVA_VERSION=$(curl -fsSL https://api.github.com/repos/OHF-Voice/linux-voice-assistant/releases/latest | jq -r .tag_name)
fi
echo "LVA version: $LVA_VERSION | user: $U | wake word: $WAKE_MODEL | name: $CLIENT_NAME"

step "2/6 PipeWire / WirePlumber"
mkdir -p /etc/alsa/conf.d
ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf /etc/alsa/conf.d/
mkdir -p /var/lib/systemd/linger && touch "/var/lib/systemd/linger/$U"
usermod -aG pipewire,audio "$U"
mkdir -p /etc/wireplumber/wireplumber.conf.d /etc/pipewire/pipewire.conf.d
cat > /etc/wireplumber/wireplumber.conf.d/50-alsa-output.conf <<'CONF'
monitor.alsa.rules = [
  { matches = [ { node.name = "~alsa_output.*" } ]
    actions = { update-props = { audio.volume = 1.0, session.suspend-timeout-seconds = 0, node.pause-on-idle = false } } }
]
CONF
cat > /etc/wireplumber/wireplumber.conf.d/51-default-volume.conf <<'CONF'
wireplumber.settings = { device.routes.default-sink-volume = 1.0 }
CONF
cat > /etc/pipewire/pipewire.conf.d/linux-voice-assistant.conf <<'CONF'
context.modules = [
  { name = libpipewire-module-rt, args = { nice.level = -11, rt.prio = 88 }, flags = [ ifexists nofail ] }
]
CONF

step "3/6 Source ($LVA_VERSION)"
if [ -d "$D/.git" ]; then
  sudo -u "$U" git -C "$D" fetch -q --depth 1 origin tag "$LVA_VERSION"
  sudo -u "$U" git -C "$D" -c advice.detachedHead=false checkout -q "$LVA_VERSION"
else
  sudo -u "$U" git -c advice.detachedHead=false clone -q --depth 1 --branch "$LVA_VERSION" \
    https://github.com/OHF-Voice/linux-voice-assistant.git "$D"
fi

step "4/6 Python environment (several minutes on a Pi 3)"
sudo -u "$U" bash -c "cd '$D' && chmod +x docker-entrypoint.sh && python3 script/setup"

step "5/6 Old Wyoming satellite services"
if [ "${DISABLE_WYOMING:-1}" = "1" ]; then
  for s in wyoming-satellite wyoming-openwakeword; do
    systemctl list-unit-files "$s.service" >/dev/null 2>&1 && systemctl disable --now "$s" 2>/dev/null && echo "disabled $s" || true
  done
fi

step "6/6 systemd service"
cat > /etc/systemd/system/linux-voice-assistant.service <<UNIT
[Unit]
Description=Linux-Voice-Assistant
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$U
WorkingDirectory=$D
Environment=PATH=$D/.venv/bin:/usr/bin:/bin
Environment=CLIENT_NAME="$CLIENT_NAME"
Environment=PULSE_SERVER="/run/user/$UID_/pulse/native"
Environment=XDG_RUNTIME_DIR="/run/user/$UID_"
Environment=PULSE_COOKIE="$D/tmp_pulse_cookie"
Environment=PREFERENCES_FILE="$D/preferences.json"
Environment=WAKE_MODEL="$WAKE_MODEL"
ExecStart=$D/docker-entrypoint.sh
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable linux-voice-assistant

echo
echo "DONE. Reboot now: sudo reboot"
echo "Log: $LOG"
