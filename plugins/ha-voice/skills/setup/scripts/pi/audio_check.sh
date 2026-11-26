#!/bin/bash
# Audio diagnostics for a Raspberry Pi voice satellite. Runs as a normal user (no sudo).
# Run remotely:  ssh USER@HOST 'bash -s' -- <mode> [args] < audio_check.sh
#
# Modes:
#   list                      sound cards, USB devices, audio stack, services holding the devices
#   levels  CARD              mixer controls of CARD (short card name like "Device", or index)
#   setlevels CARD MIC% SPK%  set capture gain and speaker volume, mute mic monitoring
#   record  CARD [SECS]       record SECS (default 4) and print peak/RMS level
#   play    CARD              play a 1 s test tone
#   echo    CARD [SECS]       record SECS then play it back (user hears themselves)
#
# CARD is used as plughw:CARD=<name>,DEV=0. If PipeWire is running (Linux Voice Assistant),
# the ALSA "default" device (routed through PipeWire) is used instead, because PipeWire owns the card.
set -uo pipefail
MODE="${1:-list}"; CARD="${2:-}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

pipewire_running() { pgrep -u "$(id -u)" -x pipewire >/dev/null 2>&1; }

dev_for() {
  if pipewire_running; then echo "default"; else
    [[ "$1" =~ ^[0-9]+$ ]] && echo "plughw:$1,0" || echo "plughw:CARD=$1,DEV=0"
  fi
}

need_card() { [ -n "$CARD" ] || { echo "ERROR: card name required (see: list)"; exit 1; }; }

level() { # prints peak and rms (dBFS) of a raw S16_LE mono file
  python3 - "$1" <<'PY'
import array, math, sys
a = array.array("h"); a.frombytes(open(sys.argv[1], "rb").read())
if not a: print("RESULT samples=0 peak=0 peak_dbfs=-inf rms_dbfs=-inf"); sys.exit()
peak = max(abs(x) for x in a); rms = math.sqrt(sum(x*x for x in a) / len(a))
db = lambda v: 20*math.log10(v/32768) if v > 0 else float("-inf")
verdict = "SILENT" if peak < 200 else "LOW" if peak < 2000 else "CLIPPING" if peak > 32000 else "OK"
print(f"RESULT samples={len(a)} peak={peak} peak_dbfs={db(peak):.1f} rms_dbfs={db(rms):.1f} verdict={verdict}")
PY
}

case "$MODE" in
  list)
    echo "== Model"; tr -d '\0' < /proc/device-tree/model 2>/dev/null; echo
    echo "== OS"; grep PRETTY_NAME /etc/os-release
    echo "== Cards (/proc/asound/cards)"; cat /proc/asound/cards
    echo "== Capture devices"; arecord -l 2>&1 | grep '^card' || echo "(none)"
    echo "== Playback devices"; aplay -l 2>&1 | grep '^card' || echo "(none)"
    echo "== USB devices"; lsusb 2>/dev/null | grep -viE 'hub|root' || true
    echo "== Audio stack"
    pipewire_running && echo "pipewire: running" || echo "pipewire: not running"
    command -v pactl >/dev/null && pipewire_running && { pactl info 2>/dev/null | grep -E 'Default S(ink|ource)'; }
    echo "== Voice services"
    for s in linux-voice-assistant wyoming-satellite wyoming-openwakeword; do
      en=$(systemctl is-enabled "$s" 2>/dev/null); ac=$(systemctl is-active "$s" 2>/dev/null)
      printf '%s: %s/%s\n' "$s" "${en:-absent}" "${ac:-unknown}"
    done
    echo "== Devices in use"
    for f in /proc/asound/card*/pcm*/sub0/status; do st=$(head -1 "$f"); [ "$st" != "closed" ] && echo "$f: $st"; done; true
    ;;
  levels)
    need_card; amixer -c "$CARD" scontents | grep -E "Simple mixer|Capabilities|Playback [0-9]|Capture [0-9]|Mono:|Front Left:"
    ;;
  setlevels)
    need_card; MIC="${3:-75}"; SPK="${4:-80}"
    amixer -c "$CARD" scontrols | sed -E "s/Simple mixer control '([^']+)'.*/\1/" | while read -r ctl; do
      caps=$(amixer -c "$CARD" sget "$ctl" | grep Capabilities)
      if [[ "$caps" == *cvolume* ]]; then amixer -q -c "$CARD" sset "$ctl" capture "${MIC}%" cap 2>/dev/null && echo "capture  $ctl -> ${MIC}%"; fi
      if [[ "$caps" == *pvolume* ]]; then
        if [[ "$ctl" =~ [Mm]ic|[Cc]apture ]]; then
          amixer -q -c "$CARD" sset "$ctl" playback 0% mute 2>/dev/null && echo "playback $ctl -> muted (avoid hearing the mic)"
        else
          amixer -q -c "$CARD" sset "$ctl" playback "${SPK}%" unmute 2>/dev/null && echo "playback $ctl -> ${SPK}%"
        fi
      fi
    done
    echo "NOTE: persist with 'sudo alsactl store' (needs sudo)."
    ;;
  record)
    need_card; SECS="${3:-4}"; D=$(dev_for "$CARD")
    echo "Recording ${SECS}s from $D ... SPEAK NOW"
    arecord -q -D "$D" -r 16000 -c 1 -f S16_LE -t raw -d "$SECS" "$TMP/r.raw" || { echo "RESULT error=record_failed device=$D"; exit 2; }
    level "$TMP/r.raw"
    ;;
  play)
    need_card; D=$(dev_for "$CARD")
    python3 -c "
import math,struct,sys
sys.stdout.buffer.write(b''.join(struct.pack('<h',int(12000*math.sin(2*math.pi*660*i/16000))) for i in range(16000)))" > "$TMP/t.raw"
    aplay -q -D "$D" -r 16000 -c 1 -f S16_LE -t raw "$TMP/t.raw" && echo "RESULT played=1 device=$D" || { echo "RESULT error=play_failed device=$D"; exit 2; }
    ;;
  echo)
    need_card; SECS="${3:-4}"; D=$(dev_for "$CARD")
    echo "Recording ${SECS}s from $D ... SPEAK NOW"
    arecord -q -D "$D" -r 16000 -c 1 -f S16_LE -t raw -d "$SECS" "$TMP/r.raw" || { echo "RESULT error=record_failed device=$D"; exit 2; }
    level "$TMP/r.raw"
    echo "Playing it back..."
    aplay -q -D "$D" -r 16000 -c 1 -f S16_LE -t raw "$TMP/r.raw" && echo "RESULT played=1"
    ;;
  *) echo "Unknown mode: $MODE"; exit 1 ;;
esac
