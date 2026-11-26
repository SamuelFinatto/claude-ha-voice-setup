# claude-ha-voice-setup

A [Claude Code](https://code.claude.com) plugin with one skill, `/ha-voice:setup`. Claude uses it to build a **Home Assistant voice assistant on a Raspberry Pi** end to end, running almost every command itself:

```
Raspberry Pi + USB mic/speaker ──▶ Home Assistant Assist
                                    ├─ Speech-to-text  : OpenRouter (Whisper, …)  via the OpenRouter Voice add-on
                                    ├─ Conversation    : any OpenRouter LLM       via HA's OpenRouter integration
                                    └─ Text-to-speech  : OpenRouter (Gemini TTS, …) via the OpenRouter Voice add-on
```

Speech-to-text and text-to-speech run through the **[OpenRouter Voice add-on](https://github.com/SamuelFinatto/ha-addon-openrouter-voice)**, a Home Assistant add-on that connects Assist to OpenRouter's audio APIs through the Wyoming protocol. Claude installs and configures it for you; you don't need to add it by hand.

> 🇧🇷 **Português:** veja [abaixo](#português).

## What Claude does for you

| Step | Claude does | You do |
|---|---|---|
| Raspberry Pi | Prints your SSH key, finds the Pi on the LAN, checks SSH and sudo | Flash Raspberry Pi OS Lite with Raspberry Pi Imager (paste the key) |
| Mic & speaker | Detects USB audio, sets levels, plays a test beep, records and measures your voice | Say whether you heard the beep, speak for 4 s |
| OpenRouter | Validates the key, picks STT/TTS/LLM models from the live catalog | Create the account, add credits, create a key, save it to a file |
| Home Assistant | Installs and configures the [OpenRouter Voice add-on](https://github.com/SamuelFinatto/ha-addon-openrouter-voice), the Wyoming and OpenRouter integrations, the LLM agent and its prompt, and the Assist pipeline, all through the HA API | Create a long-lived access token and save it to a file |
| Satellite | Installs **Linux Voice Assistant** (recommended) or **Wyoming Satellite**, connects it to HA, assigns the pipeline and wake word | Type your sudo password if the Pi asks for it |
| Test | Watches the logs while you talk and explains each stage | Say the wake word and a question |

Secrets (the HA token and the OpenRouter key) are saved by **you** to `~/.config/ha-voice-setup/` and never pasted into the chat. The helper scripts read them from disk and mask them in every output.

### Which satellite?
- **Linux Voice Assistant** (ESPHome protocol, recommended): continued conversation (keeps listening after a reply that ends with "?"), stop word, timers, announcements, two wake words, and settings in HA.
- **Wyoming Satellite**: the original, now archived upstream. Simpler, but needs the wake word for every request.

Claude asks which one you want and can switch between them later.

## Requirements
- Claude Code running on a computer **on the same LAN** as the Pi and Home Assistant (Linux, macOS or WSL), with `ssh`, `python3`, and [`uv`](https://docs.astral.sh/uv/) (recommended).
- Raspberry Pi 3B or newer (Zero 2 W works but is slow), a microSD card or SSD, and a USB microphone + speaker (a headset or USB speakerphone works best).
- Home Assistant **OS** or Supervised for the add-on. On Container/Core, Claude runs the same proxy with Docker instead.
- An [OpenRouter](https://openrouter.ai) account with a few dollars of credit.

## Install
In Claude Code:
```
/plugin marketplace add SamuelFinatto/claude-ha-voice-setup
/plugin install ha-voice@ha-voice-setup
```
Then start it:
```
/ha-voice:setup
```
Arguments: `resume` (continue a setup you started earlier, from `~/.config/ha-voice-setup/state.json`), `check` (verify an existing setup) or `troubleshoot`.

Without the plugin system, copy `plugins/ha-voice/skills/setup` to `~/.claude/skills/ha-voice-setup` and run `/ha-voice-setup`.

## What's inside
```
plugins/ha-voice/skills/setup/
├── SKILL.md                     # the workflow Claude follows
├── references/                  # per-phase recipes (Pi, audio, OpenRouter, HA API, LVA, Wyoming, troubleshooting)
└── scripts/
    ├── ha.py                    # HA REST/WebSocket/Supervisor helper (secret substitution + masking)
    ├── wyoming_probe.py         # STT+TTS round-trip test of a Wyoming server
    └── pi/
        ├── audio_check.sh       # list/levels/record/play/echo tests on the Pi
        ├── install_lva.sh       # Linux Voice Assistant + PipeWire installer (idempotent)
        └── install_wyoming_satellite.sh   # Wyoming satellite + openWakeWord installer (idempotent)
```

## Costs and privacy
Audio and text go to OpenRouter and the model providers behind it, so processing is not local. OpenRouter bills STT per second of audio, TTS per character or token, and the LLM per token. A few dollars lasts a long time at home, but set a limit on the key. **Never expose** ports 10300, 10700 or 6053 to the internet: the Wyoming and ESPHome protocols used here have no authentication by default.

## Related
- [ha-addon-openrouter-voice](https://github.com/SamuelFinatto/ha-addon-openrouter-voice): the Home Assistant add-on used for STT/TTS.
- [Linux Voice Assistant](https://github.com/OHF-Voice/linux-voice-assistant), [wyoming-satellite](https://github.com/rhasspy/wyoming-satellite), [wyoming_openai](https://github.com/roryeckel/wyoming_openai).

Community project, not affiliated with Anthropic, Home Assistant / Open Home Foundation, OpenRouter or the Raspberry Pi Foundation.

---

## Português

Plugin do [Claude Code](https://code.claude.com) com a skill `/ha-voice:setup`. Com ela, o Claude monta do zero um **assistente de voz do Home Assistant num Raspberry Pi**: STT, TTS e LLM pelo **OpenRouter** (STT e TTS pelo add-on [OpenRouter Voice](https://github.com/SamuelFinatto/ha-addon-openrouter-voice), que o Claude instala sozinho), e o satélite **Linux Voice Assistant** (recomendado) ou **Wyoming Satellite**. Ele mesmo roda quase todos os comandos: acha o Pi na rede, testa microfone e alto-falante, instala e configura o add-on, as integrações, o agente de conversa e o pipeline pela API do HA, instala o satélite e acompanha os logs no teste final.

Você só precisa:
- gravar o Raspberry Pi OS com o Raspberry Pi Imager;
- criar a conta e a chave do OpenRouter e o token do Home Assistant, salvando os dois em arquivos, sem colar no chat;
- digitar a senha do sudo, se o Pi pedir;
- falar com o assistente durante os testes.

**Instalação** (no Claude Code):
```
/plugin marketplace add SamuelFinatto/claude-ha-voice-setup
/plugin install ha-voice@ha-voice-setup
/ha-voice:setup
```
Para continuar uma configuração começada antes, use `/ha-voice:setup resume`.

## License
MIT
