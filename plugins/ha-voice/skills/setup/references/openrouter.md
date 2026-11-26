# Phase 3: OpenRouter account, key and models

OpenRouter (https://openrouter.ai) is used three times with the same key:
- **STT** (speech → text) through the OpenRouter Voice add-on: `/api/v1/audio/transcriptions`, billed per second of audio.
- **TTS** (text → speech) through the same add-on: `/api/v1/audio/speech`, billed per character / token.
- **LLM** conversation agent through HA's built-in OpenRouter integration, billed per token.

## Account and key (user does this)
1. Sign up at https://openrouter.ai (Google/GitHub/e-mail).
2. Add credits: **Settings → Credits** (a few dollars lasts a long time for a home assistant). Free models exist for LLMs but are rate limited and not suitable for STT/TTS.
3. Create a key: **Settings → API Keys → Create Key**. Suggest a name like `home-assistant` and a **credit limit** (e.g. $5/month) so a mistake cannot drain the balance.
4. Save it without pasting it in the chat. In their own terminal:
   ```bash
   mkdir -p ~/.config/ha-voice-setup && chmod 700 ~/.config/ha-voice-setup
   nano ~/.config/ha-voice-setup/openrouter_key   # paste, Ctrl+O, Enter, Ctrl+X
   chmod 600 ~/.config/ha-voice-setup/openrouter_key
   ```
   (Windows/WSL: same commands in the WSL shell. macOS: same.)

## Validate the key (never print it)
```bash
curl -sS https://openrouter.ai/api/v1/key -H "Authorization: Bearer $(tr -d ' \n' < ~/.config/ha-voice-setup/openrouter_key)" \
 | python3 -c "import json,sys; d=json.load(sys.stdin).get('data',{}); print({k:d.get(k) for k in ('label','usage','limit','limit_remaining','is_free_tier')})"
```
HTTP 401 → wrong or revoked key. `is_free_tier: true` with no credits → STT/TTS calls will fail. Ask the user to add credits.

## Choosing models (query live, catalogs change)
```bash
curl -sS "https://openrouter.ai/api/v1/models?output_modalities=transcription" | python3 -c "
import json,sys
for m in json.load(sys.stdin)['data']: print(m['id'], m.get('pricing',{}).get('prompt'))"
curl -sS "https://openrouter.ai/api/v1/models?output_modalities=speech" | python3 -c "
import json,sys
for m in json.load(sys.stdin)['data']: print(m['id'], (m.get('supported_voices') or [])[:8])"
```
- **STT**: `openai/whisper-large-v3` is the add-on default and handles many languages well. Whisper can **hallucinate** phrases on trailing silence (e.g. "Thanks for watching!", "Até a próxima!"). If that happens often, try another transcription model from the list.
- **TTS**: the model and voice must match: each model lists its own `supported_voices`. Using a voice from another model → HTTP 400 from the provider. Google Gemini TTS voices (`Kore`, `Puck`, `Zephyr`, `Charon`, `Fenrir`, `Leda`, ...) speak many languages naturally. Before configuring, verify the chosen id exists in the live list.
- **LLM** (conversation agent): must support **tool calling** to control devices. The HA OpenRouter integration only lists compatible models in its form. Suggest a fast, cheap "flash"/"mini" model for voice (latency matters more than depth). Example that was tested end-to-end: `deepseek/deepseek-v4.1-flash`. Smaller models follow the "end with a question" prompt less reliably. If the conversation does not continue consistently, suggest a stronger model.

## Costs to tell the user
Per interaction, roughly: a few seconds of STT + a short TTS sentence + one LLM call with the house context (the Assist API sends the exposed entities, so expose only what is needed: **Settings → Voice assistants → Expose**). Check spending at https://openrouter.ai/activity.
