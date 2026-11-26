# Troubleshooting (known issues, from real setups)

Always gather evidence first: satellite logs (`journalctl -u linux-voice-assistant|wyoming-satellite -n 50`), the HA pipeline debug (home-assistant.md), and the add-on logs. Find which stage failed: wake → STT → intent/LLM → TTS → playback.

| Symptom | Cause | Fix |
|---|---|---|
| Wyoming satellite log repeats `arecord: audio open error: No such file or directory` | Service uses a numeric card (`plughw:2,0`); indexes change between boots | Use `plughw:CARD=<ShortName>,DEV=0` (re-run installer) |
| Recording is `SILENT` although the device is right | USB capture gain at 0 % or capture switch off; hardware mute button | `audio_check.sh setlevels CARD 75 80`, check the device's mute button, `sudo alsactl store` |
| Replies come out of the 3.5 mm jack / HDMI | Wrong playback device (Wyoming: `--snd-command` device; LVA: PipeWire default sink) | Fix the device name / `wpctl set-default` |
| Wake word never triggers | Mic silent, wrong wake word name, sensitivity too low, user too far | Test mic; check HA wake word select; raise sensitivity (LVA entity); speak closer |
| Wake word triggers on its own | Sensitivity too high, TV/speaker echo | Lower sensitivity (LVA number entity, ~0.5–0.7); move the speaker away |
| Satellite switches wake word "by itself" (LVA log `Wake word set: X`) | A change in HA (the setup wizard or the select); slot 2 enabled | Set slot 1 / slot 2 selects in HA; slot 2 → `no_wake_word` |
| Conversation does not continue (LVA) | The reply did not END with "?" (a question in the middle does not count); local intent answered; agent prompt not applied | Check `continue_conversation` in the pipeline debug; use the prompt template; consider `prefer_local_intents=false` |
| Prompt seems ignored by voice but works via `ha.py say` | The voice session reused an old `conversation_id` (HA keeps a conversation ~5 min after the last turn) started before the prompt changed; the old history pulls the model back | Wait 5+ min of silence, or test with a new conversation; small models drift: use a stronger model |
| STT text contains phrases the user did not say ("Até a próxima!", "Thanks for watching", "Legendas pela comunidade") | Whisper hallucinating on trailing silence/noise | LVA/Wyoming: set *finished speaking detection* to `aggressive`; reduce noise; try another transcription model |
| STT transcribes the assistant's own voice | Speaker too close to the mic (echo) | Headset/speakerphone with AEC, distance, lower volume, noise suppression |
| Add-on TTS error 400 | Voice not valid for the TTS model, or response format not supported | `tts_voices` from the model's `supported_voices`; the add-on forces `pcm` |
| Add-on TTS 401/402 | Bad key / no credits | Validate key (openrouter.md), add credits |
| TTS sounds too fast/slow/chipmunk | Sample rate mismatch | Probe with `wyoming_probe.py`, it prints the rate (Gemini TTS: 24000). The add-on reports it correctly; check custom setups |
| LLM answers but cannot control devices | Agent created without `llm_hass_api: ["assist"]`, model without tool calling, entity not exposed | Reconfigure the subentry; pick a tool-calling model; expose entities |
| `ha.py` 401 | Token revoked/expired, wrong HA instance | New token |
| LVA works while SSH is open, stops after logout | Linger not enabled, PipeWire user session ends | `sudo loginctl enable-linger USER` (installer does it) and reboot |
| LVA log `PulseAudio is not running` loop | PipeWire user services not started (no linger, user not in groups yet) | Reboot after install; check `systemctl --user status pipewire-pulse` |
| ESPHome flow asks for an encryption key | LVA started with `ENABLE_ENCRYPTION=1` | Read `~/linux-voice-assistant/encryption.key` on the Pi (it is a secret; do not print it, use `{{file:...}}` after copying it locally with scp and chmod 600) |
| HA lost the satellite after a router reboot | Pi IP changed | DHCP reservation; update the integration host |
| `Host key verification failed` | Pi re-flashed | `ssh-keygen -R HOST` |
| `sudo: a password is required` from your commands | No passwordless sudo | See raspberry-pi.md sudo strategy |

## Boot checklist (after the user reboots the Pi)
```bash
ssh USER@HOST 'uptime; systemctl is-enabled linux-voice-assistant wyoming-satellite wyoming-openwakeword 2>&1 | paste -sd" "; \
  systemctl is-active linux-voice-assistant wyoming-satellite 2>&1 | paste -sd" "; loginctl show-user $USER -p Linger; \
  journalctl -b -u linux-voice-assistant -u wyoming-satellite --no-pager | grep -E "Server started|Connected|error" | tail -5'
```
LVA ready ~45 s after power on; HA reconnects within ~1–2 min.

## Undervoltage / USB dropouts
`vcgencmd get_throttled` ≠ `0x0` → better power supply; avoid unpowered USB hubs.
