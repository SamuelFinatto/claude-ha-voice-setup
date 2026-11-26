# Phase 8: Wyoming Satellite (deprecated upstream)

Upstream: https://github.com/rhasspy/wyoming-satellite. **Archived.** Its README points to Linux Voice Assistant as the replacement. Tell the user before installing: it works, but gets no fixes, and has no continued conversation, timers or announcements. Wake word detection runs locally with https://github.com/rhasspy/wyoming-openwakeword.

Ports: satellite `10700` (HA connects to it), openWakeWord `10400` (bound to 127.0.0.1 by the installer).

## Install
You need the stable ALSA names from the audio phase (`plughw:CARD=<ShortName>,DEV=0`). Never use numeric indexes like `plughw:1,0`.
```bash
scp ${CLAUDE_SKILL_DIR}/scripts/pi/install_wyoming_satellite.sh USER@HOST:~/
ssh USER@HOST 'sudo -n env MIC_DEVICE="plughw:CARD=X,DEV=0" SND_DEVICE="plughw:CARD=X,DEV=0" WAKE_WORD=hey_jarvis SAT_NAME="Voice Pi" bash ~/install_wyoming_satellite.sh'
# or the user runs it with: ssh -t USER@HOST 'sudo env ... bash ~/install_wyoming_satellite.sh'
```
Wake words (openWakeWord built-ins): `okay_nabu`, `hey_jarvis`, `alexa`, `hey_mycroft`, `hey_rhasspy`.
The script installs packages, clones both repos to `~/wyoming-satellite` and `~/wyoming-openwakeword`, runs `script/setup` (venvs), disables LVA if present, writes both systemd units, stores ALSA levels and restarts. Re-run it to change devices or the wake word (idempotent). Log: `~/install-wyoming.log`.

## Verify
```bash
ssh USER@HOST '
systemctl is-active wyoming-openwakeword wyoming-satellite
journalctl -u wyoming-satellite -n 20 --no-pager | grep -v "Recording raw"
journalctl -u wyoming-openwakeword -n 10 --no-pager
ss -ltn | grep -E ":(10700|10400)"'
```
Expected: `Connected to services`, `Waiting for wake word` (after HA connects: `Connected to server`). Two `Failed to get info from wake service` warnings right after start are normal (the model is still loading).
`arecord: main:850: audio open error: No such file or directory`, repeating every 3 s, means the MIC_DEVICE name is wrong or the card is missing. Re-run with the right `CARD=` name.

## Connect to HA
Wyoming Protocol integration with `{"host":"PI_IP","port":10700}` (see home-assistant.md). The device gets an assistant select (pipeline), noise suppression, auto gain and finished-speaking detection entities. Assign the pipeline with `select.select_option`.

## Notes
- Playback runs at 22050 Hz through `plughw` (resampled). TTS from the add-on is 24 kHz PCM; the satellite converts it.
- For a speaker next to the mic, consider `--mic-auto-gain 5 --mic-noise-suppression 2` (add to ExecStart) to reduce echo-triggered wakes.
- To change only the wake word, re-run the installer with a new `WAKE_WORD` (it rewrites both units).
