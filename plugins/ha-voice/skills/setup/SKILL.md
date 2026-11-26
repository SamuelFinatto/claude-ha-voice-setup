---
name: setup
description: Guided, mostly hands-off setup of a Raspberry Pi voice satellite for Home Assistant Assist using OpenRouter for speech-to-text, text-to-speech and the LLM conversation agent. Covers the Pi on the network with SSH, the USB mic and speaker, the OpenRouter account and key, the Home Assistant token, the OpenRouter Voice add-on, the Wyoming and OpenRouter integrations, the Assist pipeline, and the satellite software (Linux Voice Assistant or the older Wyoming Satellite). Can resume a partly done setup and troubleshoot an existing one.
when_to_use: Use when the user wants to build, finish, resume, fix or check a Raspberry Pi voice assistant or satellite for Home Assistant, Assist with OpenRouter, wyoming-satellite, linux-voice-assistant, or a wake word / mic / speaker problem on such a setup.
argument-hint: "[resume | check | troubleshoot]"
license: MIT
compatibility: Claude Code (needs Bash, ssh/scp and LAN access to the Pi and Home Assistant)
---

# Home Assistant voice satellite on a Raspberry Pi (OpenRouter STT/TTS/LLM)

You are setting up, end to end, a voice assistant made of:

```
Raspberry Pi + USB mic/speaker ──(satellite software)──▶ Home Assistant
                                                          ├─ STT : "OpenRouter Voice" add-on (Wyoming) → OpenRouter
                                                          ├─ LLM : OpenRouter integration (conversation agent)
                                                          └─ TTS : "OpenRouter Voice" add-on (Wyoming) → OpenRouter
```

Satellite software, the user chooses:
- **Linux Voice Assistant (LVA)**: recommended. ESPHome protocol. Supports continued conversation (keeps listening after a reply that ends with "?"), a stop word, timers, announcements, a media player, two wake words, and settings in HA. Uses PipeWire.
- **Wyoming Satellite**: the original, now **deprecated / archived** upstream. Simpler (raw ALSA), but each interaction needs the wake word again. Offer it when the user wants it or LVA fails on their hardware.

Arguments: `$ARGUMENTS` (`resume` = continue from the state file; `check` = only verify an existing setup; `troubleshoot` = go to references/troubleshooting.md flow).

## Operating principles

1. **Do the work yourself.** Run every command you can (SSH to the Pi, HA API, OpenRouter API). Only hand the user what physically or legally needs them: flashing the SD card, plugging hardware, creating accounts/keys/tokens, typing a sudo password, speaking into the mic, confirming they heard sound.
2. **Talk in the user's language** (detect from their messages). Keep messages short and concrete. When the user must do something, give numbered steps and the exact command or click path.
3. **Ask questions in one grouped round** with AskUserQuestion when possible, recommended option first.
4. **Secrets never pass through the chat or the logs.** The HA token and the OpenRouter key are written by the user into files under `~/.config/ha-voice-setup/` (mode 600). Never `cat`, `echo` or print them; read them only inside the helper scripts or as `$(cat file)` inside a command whose output does not echo them. If the user pastes a secret in the chat anyway, use it, tell them it is now in the conversation history, and suggest rotating it later.
5. **Verify every step** before moving on (a command's output, a log line, an API response). Report failures as they are; do not claim success you have not observed.
6. **Confirm before costly or destructive actions**: replacing an existing satellite install, deleting HA config entries/devices, rebooting the Pi while the user may be using it, anything that spends money beyond small test calls.
7. **Keep state** in `~/.config/ha-voice-setup/state.json` (create the dir with mode 700). Record non-secret facts as you learn them: `pi_host`, `pi_user`, `pi_model`, `mic_card`, `speaker_card`, `satellite` (`lva`|`wyoming`), `ha_url`, `language`, `wake_word`, `addon_slug`, `wyoming_entry_id`, `stt_entity`, `tts_entity`, `tts_voice`, `openrouter_entry_id`, `agent_entity`, `pipeline_id`, `completed_steps` (list). On `resume`, read it, re-verify the last completed step quickly, and continue.

Helper paths (use them; they are bundled with this skill):
- `${CLAUDE_SKILL_DIR}/scripts/ha.py`: HA REST / WebSocket / Supervisor helper. Run with `uv run ${CLAUDE_SKILL_DIR}/scripts/ha.py ...` (uv installs `websockets` on the fly). Without uv: `python3 -m pip install --user websockets` then `python3 ${CLAUDE_SKILL_DIR}/scripts/ha.py ...`.
- `${CLAUDE_SKILL_DIR}/scripts/wyoming_probe.py HOST PORT`: STT+TTS round trip against a Wyoming server (stdlib only).
- `${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh`: run on the Pi with `ssh U@H 'bash -s' -- <mode> [args] < ${CLAUDE_SKILL_DIR}/scripts/pi/audio_check.sh`.
- `${CLAUDE_SKILL_DIR}/scripts/pi/install_lva.sh`, `install_wyoming_satellite.sh`: root installers, copied to the Pi with `scp`.

Detailed recipes live in `references/`. Read the relevant file when you reach that phase (not all up front).

## Phase 0: Discovery (one grouped round of questions)

First check local prerequisites quietly: `ssh`, `scp`, `curl`, `python3`, `uv` (optional), an SSH key (`~/.ssh/id_ed25519.pub`; if missing, create one with `ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519`).

Then ask (AskUserQuestion, skip what is already known from state or the conversation):
1. **Satellite software**: Linux Voice Assistant (Recommended) or Wyoming Satellite (deprecated, no continued conversation).
2. **Raspberry Pi status**: brand new / needs OS; OS installed but not on network or no SSH; already reachable by SSH (ask host + user).
3. **Audio hardware**: USB headset; USB mic + USB speaker; USB conference speakerphone; ReSpeaker/HAT; 3.5 mm speaker + USB mic. (Speakerphones and headsets avoid echo best. A plain USB speaker next to a USB mic can make the mic hear the assistant.)
4. **OpenRouter**: already has an account with credits and an API key; has an account but no key; no account.
5. **Home Assistant**: installation type (Home Assistant OS / Supervised = add-ons available; Container / Core = no add-ons) and its URL on the LAN (e.g. `http://192.168.1.10:8123` or `http://homeassistant.local:8123`).
6. Language for the assistant (default: the user's language) and a wake word (LVA: `okay_nabu`, `hey_jarvis`, `alexa`, `hey_mycroft`, `okay_computer`, `hey_home_assistant`, `hey_luna`, `hey_morgan`; Wyoming: `okay_nabu`, `hey_jarvis`, `alexa`, `hey_mycroft`, `hey_rhasspy`). No official wake word exists for Portuguese or most non-English languages; proper names like "Hey Jarvis" or "Alexa" work best across accents.

## Phase 1: Raspberry Pi on the network with SSH → `references/raspberry-pi.md`

Goal: `ssh -o BatchMode=yes USER@HOST true` works with key auth, and you know whether `sudo -n true` works.
- If the Pi needs an OS: guide Raspberry Pi Imager with OS customisation (hostname, user, Wi-Fi, SSH with **public-key auth**, paste the user's public key that you print for them). Recommend Raspberry Pi OS Lite 64-bit.
- Find the Pi (`<hostname>.local`, mDNS, ARP/neighbour table, optional nmap). Confirm with the user before scanning their network.
- Install the key if needed (`ssh-copy-id`, the user types the password once in their own terminal).
- **sudo strategy**: if `sudo -n true` fails, ask the user to choose: (a) temporary passwordless sudo for the duration of setup, removed at the end (least work); or (b) you prepare scripts and they run `ssh -t USER@HOST 'sudo ~/script.sh'` in their own terminal each time. See the reference for the exact sudoers drop-in and its removal.
- Recommend a DHCP reservation for the Pi IP in their router.

## Phase 2: Microphone and speaker → `references/audio.md`

Run `audio_check.sh list`, identify the USB card name(s) (stable names like `CARD=Device`, never numeric indexes, they change between boots). Then:
- `setlevels CARD 75 80`, then `play CARD`, then ask "Did you hear a beep?".
- `record CARD 4` while the user speaks. Run the record command in the background, tell the user to speak right away. Check `verdict` (`OK`, `LOW`, `SILENT`, `CLIPPING`), adjust gain and retry.
- Optionally `echo CARD` so the user hears themselves.
- Persist ALSA levels with `sudo alsactl store`.

## Phase 3: OpenRouter → `references/openrouter.md`

Guide account + credits + API key creation (suggest a spending limit on the key). The user saves the key to `~/.config/ha-voice-setup/openrouter_key` (mode 600) in their own terminal. Validate it with the `/api/v1/key` endpoint without printing it. Pick STT/TTS models and voices by querying the models API (do not trust hardcoded model ids; catalogs change).

## Phase 4: Home Assistant access → `references/home-assistant.md`

User creates a long-lived access token (Profile → Security) and saves it to `~/.config/ha-voice-setup/ha_token` (mode 600). You write the URL to `~/.config/ha-voice-setup/ha_url`. Run `ha.py check`: version, language, and whether the Supervisor (add-ons) is available.

## Phase 5: STT/TTS in Home Assistant (OpenRouter Voice add-on)

With Supervisor: via `ha.py sup`, add the add-on repository `https://github.com/SamuelFinatto/ha-addon-openrouter-voice`, install `openrouter_voice`, set options (API key read from the key file inside the command, models, voices, language), start it, check logs. Verify with `wyoming_probe.py <ha-host> 10300`. Then add the **Wyoming Protocol** integration (host = HA host, port 10300) through the config-flow API and record the `stt.*` / `tts.*` entity ids.
Without Supervisor (Container/Core): run the same proxy as a Docker container on the Pi or another always-on host (reference has the exact `docker run`), then add the Wyoming integration pointing at it.

## Phase 6: LLM conversation agent (OpenRouter integration)

Via config-flow API: add the **OpenRouter** integration with the key, then a **conversation** subentry: model (must support tool calling; let the user pick from the flow's model list, suggest a fast/cheap "flash/mini" model), `llm_hass_api: ["assist"]` so it can control the house, and the prompt from the reference (short spoken answers in the user's language; for LVA, end every answer with a follow-up question so the conversation continues; a goodbye without "?" when the user is done). Test with `ha.py say "<question>" <agent_entity>` and check `continue_conversation`.

## Phase 7: Assist pipeline

Create a pipeline via WebSocket (`assist_pipeline/pipeline/create`) with: language, the OpenRouter agent, the Wyoming STT/TTS entities, a TTS voice. Ask whether to make it the preferred pipeline. Ask about `prefer_local_intents`: on = simple commands ("turn on the kitchen light") are handled locally, fast and free, but those replies end the conversation; off = everything goes through the LLM (slower, costs tokens, always conversational).

## Phase 8: Satellite on the Pi → `references/satellite-lva.md` or `references/satellite-wyoming.md`

Copy the installer to the Pi, run it with sudo (yourself if passwordless sudo, otherwise the user runs it), reboot if LVA, verify services, audio routing and logs. Then connect it to HA through the config-flow API (LVA: ESPHome integration, host:6053, or a discovered flow in progress; Wyoming: Wyoming Protocol integration, host:10700). Assign the pipeline (satellite's `select.*_assistant` entity) and the wake word (LVA: `select.*_wake_word`). Remove a stale old satellite device only after asking.

## Phase 9: End-to-end test and handover

1. Tell the user to say the wake word plus a question; watch the satellite logs live (`journalctl -u <service> -f` via SSH with a timeout) and the HA pipeline debug (`assist_pipeline/pipeline_debug/list` + `get`). Show what happened at each stage: wake, STT text, LLM answer, `continue_conversation`, TTS played.
2. For LVA, test a follow-up without the wake word.
3. Ask the user to reboot the Pi (or do it with consent) and verify everything comes back (`references/troubleshooting.md` has the boot checklist).
4. Remove temporary passwordless sudo if you added it. Tell the user they can revoke the HA token when you no longer need it.
5. Final summary: what is installed where, entity/pipeline names, how to change wake word, model, voice and prompt, costs (OpenRouter bills STT per second, TTS per character, LLM per token), and the security note: never expose ports 10300/10700/6053 to the internet.

Any failure → `references/troubleshooting.md` (known issues: numeric ALSA card index changed, capture gain at 0, conversation not continuing, Whisper hallucinated phrases, stale conversation context, add-on TTS 400 errors, wake word slot 2, and more).
