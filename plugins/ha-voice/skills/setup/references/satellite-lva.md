# Phase 8: Linux Voice Assistant (recommended)

Upstream: https://github.com/OHF-Voice/linux-voice-assistant (Open Home Foundation). ESPHome protocol on port 6053, peripheral WebSocket API on 6055. Needs PipeWire (or PulseAudio). Supports continued conversation, stop word, timers, announcements, media player, 2 wake words, and runtime settings in HA.

## Install
```bash
scp ${CLAUDE_SKILL_DIR}/scripts/pi/install_lva.sh USER@HOST:~/
# passwordless sudo (you run it; ~5–15 min on a Pi 3, run with a long timeout or in background and tail the log):
ssh USER@HOST 'sudo -n env WAKE_MODEL=<wake_word> CLIENT_NAME="<Name>" bash ~/install_lva.sh'
# otherwise the user runs, in their own terminal:
#   ssh -t USER@HOST 'sudo env WAKE_MODEL=<wake_word> CLIENT_NAME="<Name>" bash ~/install_lva.sh && sudo reboot'
```
Optional env: `LVA_VERSION=v1.1.18` (pin; default = latest release), `LVA_USER`, `DISABLE_WYOMING=0`.
The script: apt packages (PipeWire, libmpv, build tools), PipeWire/WirePlumber tuning, linger for the user, clones the tag to `~/linux-voice-assistant`, runs `script/setup` (venv), disables the old Wyoming services if present (it does not delete them), and creates and enables `linux-voice-assistant.service`. Log: `~/install-lva.log`.

**Reboot afterwards** (new groups + the PipeWire user session): `ssh USER@HOST 'sudo -n reboot'` (with consent) or the user does it. Wait ~60–90 s, then verify.

## Verify after reboot
```bash
ssh USER@HOST '
systemctl is-active linux-voice-assistant; loginctl show-user $USER -p Linger
systemctl --user is-active pipewire pipewire-pulse wireplumber
pactl info | grep -E "Default S(ink|ource)"; pactl list short sinks; pactl list short sources
journalctl -u linux-voice-assistant -b --no-pager | tail -20
ss -ltn | grep -E ":(6053|6055)"
cat ~/linux-voice-assistant/preferences.json'
```
Expected: active; `Linger=yes`; PipeWire active; Default Sink/Source = the USB device (not `platform-...mailbox`/HDMI/headphones jack); log line `Server started (host=<ip>, port=6053)`.

Wrong default device → as the user (no sudo):
```bash
ssh USER@HOST 'wpctl status | sed -n "/Audio/,/Video/p"'      # find the ids of the USB sink and source
ssh USER@HOST 'wpctl set-default <sink_id>; wpctl set-default <source_id>'
```
WirePlumber remembers the choice. Alternatively set `AUDIO_OUTPUT_DEVICE` / `AUDIO_INPUT_DEVICE` in the service (list names with `Environment=LIST_DEVICES=1` once and read the journal).

Speaker test through PipeWire: `ssh USER@HOST 'paplay ~/linux-voice-assistant/sounds/wake_word_triggered.flac'`, then ask the user whether they heard it.

## Connect to HA
See home-assistant.md, "Phase 8 (HA side)". After the ESPHome entry is created the log shows `Connected to Home Assistant - Configuration handshake completed`.

## Settings
- Wake words, sensitivities, mic volume, auto gain, noise suppression and the pipeline are HA entities on the device. They are stored in `~/linux-voice-assistant/preferences.json`. After the first connection, **the HA selects win** over `WAKE_MODEL` in the service.
- Bundled wake words (v1.1.x): `okay_nabu`, `hey_jarvis`, `alexa`, `hey_mycroft`, `okay_computer`, `hey_home_assistant`, `hey_luna`, `hey_morgan`, `choo_choo_homie`, plus the openWakeWord "(OWW)" variants. Custom `.tflite` + `.json` models can be dropped in the wake word dir (see upstream docs).
- Other service env vars (add `Environment=...` lines with `sudo systemctl edit --full linux-voice-assistant`, then restart): `ENABLE_THINKING_SOUND=1`, `CONTINUE_CONVERSATION_DELAY`, `MIC_NOISE_SUPPRESSION`, `MIC_AUTO_GAIN`, `ENABLE_ENCRYPTION=1` (then HA asks for the key in `encryption.key` next to `preferences.json`), `REFACTORY_SECONDS`. Env values override UI settings and lock them.

## How continued conversation works
HA decides: after a reply, if the conversation agent's response **ends with "?"**, HA sets `continue_conversation=1` and LVA reopens the mic (after `CONTINUE_CONVERSATION_DELAY`, 0.5 s) without the wake word. If the user stays silent, the pipeline ends (low "pipeline ended" sound) and it waits for the wake word again. Replies produced by **local intents** (`prefer_local_intents`) never end with "?", so they end the conversation. See the prompt templates in home-assistant.md.

## Rollback to Wyoming
`sudo systemctl disable --now linux-voice-assistant` and `sudo systemctl enable --now wyoming-openwakeword wyoming-satellite` (if they were installed before), or run `install_wyoming_satellite.sh`.
