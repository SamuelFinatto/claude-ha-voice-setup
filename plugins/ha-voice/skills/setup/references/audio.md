# Phase 2: Microphone and speaker

Script: `${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh`, run remotely:
```bash
ssh USER@HOST 'bash -s' -- list            < ${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh
ssh USER@HOST 'bash -s' -- levels CARD     < ${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh
ssh USER@HOST 'bash -s' -- setlevels CARD 75 80 < ${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh
ssh USER@HOST 'bash -s' -- play CARD       < ${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh
ssh USER@HOST 'bash -s' -- record CARD 4   < ${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh
ssh USER@HOST 'bash -s' -- echo CARD 4     < ${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh
```

## Identify the devices
- From `list`, the USB device shows in `/proc/asound/cards` as `N [ShortName ]: USB-Audio - Long name`. **Use the short name** (`CARD=ShortName`). The number `N` changes between boots and when devices are plugged in a different order. A service that uses `plughw:2,0` breaks at random. This is the #1 cause of "the satellite stopped hearing me".
- The built-in `bcm2835 Headphones` (3.5 mm jack) and `vc4hdmi` are playback only. Do not use them for the mic.
- If no capture device exists: the mic is not detected. Ask the user to replug it, try another USB port, and check `lsusb` and `dmesg | tail -30`.
- Mic and speaker can be different cards (e.g. USB mic + 3.5 mm speaker). Record both names.
- Ask the user to confirm which physical device is which if more than one USB audio device is present.

## Levels
- Many USB devices boot with the capture gain at 0 % or muted. `setlevels CARD 75 80` sets capture gain on capture controls, the volume on playback controls, and mutes "Mic" *playback* (the hardware monitoring that makes the user hear themselves).
- Persist: `sudo alsactl store` (needs sudo; ALSA restores it at boot). With LVA, PipeWire/WirePlumber also keep volumes; LVA has Mic volume / auto-gain entities in HA.

## Tests (always involve the user)
1. `play CARD` → ask "Did you hear a short beep from the speaker?" If no: wrong card, volume 0/muted (`levels CARD`), speaker off/unplugged, or the jack is used instead of USB.
2. `record CARD 4` → start it, then tell the user "speak normally now for 4 seconds" (send the message before or right as you run it; the command blocks for 4 s). Read `RESULT ... verdict=`:
   - `OK` (peak 2000–32000): good.
   - `LOW`: raise capture to 90–100 % and retry; ask the user to speak at ~1 m from the mic.
   - `SILENT`: wrong card, capture switch off (`levels`), hardware mute button on the device (headsets often have one), or the mic is not plugged in.
   - `CLIPPING`: lower capture to 50–60 %.
   - `error=record_failed`: device busy (a satellite service is using it, so stop it or test through PipeWire) or wrong name.
3. Optional `echo CARD 4` so the user hears their own recording. Good for checking noise and distortion.

## Echo / feedback
If the speaker is close to the mic (not a headset or speakerphone), the mic hears the assistant's replies. This can cause false transcriptions and false wake words. Recommend a speakerphone with echo cancellation (Jabra/Anker type), physical separation, or a lower speaker volume. With LVA, also enable noise suppression in HA.

## Device busy during tests
- Wyoming satellite running → it holds the card. Either `sudo systemctl stop wyoming-satellite` during tests or rely on its logs.
- LVA/PipeWire running → `audio_check.sh` automatically uses the `default` ALSA device (routed through PipeWire). Check defaults with `pactl info | grep Default`, `pactl list short sinks`, `pactl list short sources`. Fix with `wpctl status` + `wpctl set-default <id>` (run as the LVA user, no sudo).
