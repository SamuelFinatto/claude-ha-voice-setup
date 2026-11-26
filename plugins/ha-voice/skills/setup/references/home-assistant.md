# Phases 4–7: Home Assistant (token, add-on, integrations, agent, pipeline)

All API calls go through `ha.py` (alias below). It reads the URL and token from `~/.config/ha-voice-setup/`, substitutes `{{file:PATH}}` secrets, and masks secrets in its output.
```bash
HA="uv run -q ${CLAUDE_SKILL_DIR}/scripts/ha.py"
```

## Phase 4: Access

1. Write the URL yourself (LAN URL, not a cloud/remote URL if avoidable):
   `mkdir -p ~/.config/ha-voice-setup && chmod 700 ~/.config/ha-voice-setup && echo "http://HA_IP:8123" > ~/.config/ha-voice-setup/ha_url`
2. The user creates a token: HA → click their **profile** (bottom left) → **Security** tab → **Long-lived access tokens → Create token** → name `voice-setup` → copy. The user must be an **administrator** (needed for add-ons and integrations).
3. The user saves it in their own terminal (never in the chat):
   ```bash
   nano ~/.config/ha-voice-setup/ha_token   # paste, Ctrl+O, Enter, Ctrl+X
   chmod 600 ~/.config/ha-voice-setup/ha_token
   ```
4. `$HA check`: expect `ok: true`. `has_supervisor: true` means Home Assistant OS / Supervised (add-ons available). Record `language` (pipeline default) and `version`.
   - 401 → wrong token or URL. Connection refused → wrong host/port, or HA only reachable by HTTPS (use `https://...`).

## Phase 5: STT/TTS: OpenRouter Voice add-on (with Supervisor)

Add-on repo: `https://github.com/SamuelFinatto/ha-addon-openrouter-voice`, add-on slug suffix `openrouter_voice`. It wraps `wyoming_openai` and exposes Wyoming on port 10300.

```bash
$HA sup POST /store/repositories '{"repository":"https://github.com/SamuelFinatto/ha-addon-openrouter-voice"}'   # "already exists" error is fine
$HA sup GET /store/addons | python3 -c "import json,sys; [print(a['slug'],a['installed'] if 'installed' in a else '',a['version']) for a in json.load(sys.stdin)['addons'] if a['slug'].endswith('openrouter_voice')]"
SLUG=<hash>_openrouter_voice
$HA sup POST /store/addons/$SLUG/install          # pulls the image; can take a few minutes
$HA sup GET /addons/$SLUG/info                     # state, hostname, options (key masked)
```
Set options: the Supervisor replaces the **whole** options object, so send every key:
```bash
$HA sup POST /addons/$SLUG/options '{"options":{
  "openrouter_api_key":"{{file:~/.config/ha-voice-setup/openrouter_key}}",
  "stt_model":"openai/whisper-large-v3",
  "tts_model":"<tts model id from the live list>",
  "tts_voices":"<space separated voices valid for that model>",
  "tts_speed":1.0,
  "languages":"<pt|en|es|...>",
  "log_level":"INFO"}}'
$HA sup POST /addons/$SLUG/start
$HA rest GET /api/hassio/addons/$SLUG/logs | tail -20     # expect "Iniciando wyoming_openai" and no errors
python3 ${CLAUDE_SKILL_DIR}/scripts/wyoming_probe.py HA_IP 10300 --lang <lang>       # TTS OK + transcript
```
`boot` is `auto` by default (starts with HA). If the probe fails with TTS 400, the voice does not belong to the model. Fix `tts_voices`.

**Wyoming integration for the add-on** (config flow, two calls):
```bash
$HA rest POST /api/config/config_entries/flow '{"handler":"wyoming"}'            # -> flow_id, form host/port
$HA rest POST /api/config/config_entries/flow/<flow_id> '{"host":"HA_IP","port":10300}'   # -> type create_entry, result.entry_id
```
(`host` can also be the add-on `hostname` from `/addons/$SLUG/info`, e.g. `xxxxxxxx-openrouter-voice`, which stays on HA's internal network.) Then find its entities:
```bash
$HA ws '[{"type":"config/entity_registry/list"}]' | python3 -c "
import json,sys
for e in json.load(sys.stdin)[0]:
  if e['platform']=='wyoming' and e['entity_id'].split('.')[0] in ('stt','tts'): print(e['entity_id'], e['config_entry_id'])"
```
Typical ids: `stt.openai`, `tts.openai` (named after the Wyoming program).

### Without Supervisor (HA Container / Core)
No add-ons. Run the same proxy as a container on an always-on Docker host (can be the Pi itself, if Docker is installed and the user agrees):
```bash
docker run -d --name openrouter-voice --restart unless-stopped -p 10300:10300 \
  -e WYOMING_URI=tcp://0.0.0.0:10300 -e WYOMING_LANGUAGES=<lang> \
  -e STT_OPENAI_URL=https://openrouter.ai/api/v1 -e STT_OPENAI_KEY="$(cat ~/.config/ha-voice-setup/openrouter_key)" \
  -e STT_MODELS=openai/whisper-large-v3 -e STT_BACKEND=OPENAI \
  -e TTS_OPENAI_URL=https://openrouter.ai/api/v1 -e TTS_OPENAI_KEY="$(cat ~/.config/ha-voice-setup/openrouter_key)" \
  -e TTS_MODELS=<tts model> -e TTS_VOICES="<voices>" -e TTS_BACKEND=OPENAI -e TTS_SPEED=1.0 \
  -e TTS_EXTRA_BODY='{"response_format": "pcm"}' \
  ghcr.io/roryeckel/wyoming_openai:latest
```
(The key file must exist on that host. Copy it with `scp` and `chmod 600`. `response_format: pcm` is required: OpenRouter's speech API does not return WAV.) Then add the Wyoming integration with that host and port 10300.

## Phase 6: LLM agent (OpenRouter integration)

```bash
$HA rest POST /api/config/config_entries/flow '{"handler":"open_router"}'
$HA rest POST /api/config/config_entries/flow/<flow_id> '{"api_key":"{{file:~/.config/ha-voice-setup/openrouter_key}}"}'   # -> entry_id
```
If an `open_router` entry already exists (`$HA ws '[{"type":"config_entries/get","domain":"open_router"}]'`), reuse it.

Conversation agent = a **subentry**:
```bash
$HA rest POST /api/config/config_entries/subentries/flow '{"handler":["<entry_id>","conversation"],"source":"user"}'
#   -> form with fields: model (select, required), prompt (template), llm_hass_api (list, ["assist"]), web_search ("off", ...)
#   The model select options list every compatible model. Show the user a short list of suitable fast models and let them pick.
$HA rest POST /api/config/config_entries/subentries/flow/<flow_id> '{"model":"<model id>","prompt":"<prompt>","llm_hass_api":["assist"],"web_search":"off"}'
```
To read or change an existing agent's settings, open a reconfigure flow and abort it (reading) or submit it (changing):
```bash
$HA rest POST /api/config/config_entries/subentries/flow '{"handler":["<entry_id>","conversation"],"subentry_id":"<subentry_id>","source":"reconfigure"}'
#   suggested values are in data_schema[].description.suggested_value
$HA rest DELETE /api/config/config_entries/subentries/flow/<flow_id>     # abort without saving
```
Subentries: `$HA ws '[{"type":"config_entries/subentries/list","entry_id":"<entry_id>"}]'`. Agent entity: entity registry, `platform == "open_router"`, domain `conversation`.

### Prompt templates (write it in the user's language)

LVA (continued conversation):
```
Responda sempre em português do Brasil, de forma curta, pois a resposta será falada.

Ao final de TODA resposta, faça uma pergunta curta oferecendo mais ajuda
(ex.: "Mais alguma coisa?", "Posso ajudar em algo mais?"). Varie a frase.
A pergunta deve ser SEMPRE a última frase e terminar com "?".

Exceção: se o usuário indicar que terminou (ex.: "não", "só isso", "não precisa",
"obrigado, é isso", "pode parar", "tchau"), responda com uma despedida curta
SEM pergunta e SEM ponto de interrogação (ex.: "Beleza, até mais!").
```
English equivalent:
```
Always answer in English, briefly, because the answer will be spoken aloud.

At the end of EVERY answer, ask a short follow-up offering more help
(e.g. "Anything else?", "Can I help with something else?"). Vary the wording.
The question must ALWAYS be the last sentence and end with "?".

Exception: if the user signals they are done ("no", "that's all", "thanks, that's it",
"stop", "bye"), reply with a short goodbye WITHOUT a question mark (e.g. "Okay, see you!").
```
Wyoming satellite: drop the follow-up rules (it cannot continue a conversation). Keep "short, spoken answers in <language>".

Test (fresh conversation each call; pass the returned conversation_id to test multi-turn):
```bash
$HA say "<question in user's language>" conversation.<agent>
```
Expect `continue_conversation=True` for LVA prompts.

### Exposed entities
The LLM can only see and control entities exposed to Assist: **Settings → Voice assistants → Expose**. Remind the user. Fewer exposed entities means fewer tokens per request and fewer mistakes.

## Phase 7: Assist pipeline

```bash
$HA ws '[{"type":"assist_pipeline/pipeline/list"}]'
$HA ws '[{"type":"assist_pipeline/pipeline/create",
  "name":"Voice (OpenRouter)",
  "language":"<pt|en|...>", "conversation_engine":"conversation.<agent>", "conversation_language":"*",
  "stt_engine":"stt.<wyoming>", "stt_language":"<lang>",
  "tts_engine":"tts.<wyoming>", "tts_language":"<lang>", "tts_voice":"<voice, e.g. Kore>",
  "wake_word_entity":null, "wake_word_id":null,
  "prefer_local_intents":true}]'
$HA ws '[{"type":"assist_pipeline/pipeline/set_preferred","pipeline_id":"<id>"}]'     # only if the user agrees
```
To change an existing pipeline use `assist_pipeline/pipeline/update` with `pipeline_id` plus **all** fields above.

Pipeline debug (what really happened in the last runs: STT text, agent, answer, continue flag):
```bash
$HA ws '[{"type":"assist_pipeline/pipeline_debug/list","pipeline_id":"<id>"}]'
$HA ws '[{"type":"assist_pipeline/pipeline_debug/get","pipeline_id":"<id>","pipeline_run_id":"<run id>"}]'
#  events: stt-end.data.stt_output.text, intent-start.data.conversation_id / prefer_local_intents,
#          intent-end.data.processed_locally / intent_output.continue_conversation / response.speech.plain.speech
```

## Phase 8 (HA side): connect the satellite

**LVA (ESPHome protocol, port 6053).** HA usually discovers it by mDNS. Check flows in progress first:
```bash
$HA ws '[{"type":"config_entries/flow/progress"}]'     # look for handler "esphome" with the Pi host
$HA rest POST /api/config/config_entries/flow/<flow_id> '{}'       # confirm a discovered flow
# otherwise start one:
$HA rest POST /api/config/config_entries/flow '{"handler":"esphome"}'
$HA rest POST /api/config/config_entries/flow/<flow_id> '{"host":"PI_IP","port":6053}'
```
If the flow asks for an encryption key, LVA was started with encryption. Read the key file on the Pi (see satellite-lva.md).

**Wyoming satellite (port 10700):** same as the add-on flow, with `{"host":"PI_IP","port":10700}`.

Then configure the satellite's entities (names vary with the device name and the HA language):
```bash
$HA entities <device_slug>        # e.g. voice_pi
$HA rest POST /api/services/select/select_option '{"entity_id":"select.<device>_assistant","option":"<pipeline name>"}'
$HA rest POST /api/services/select/select_option '{"entity_id":"select.<device>_wake_word","option":"Hey Jarvis"}'
```
LVA exposes **two** assistant selects and **two** wake word selects (slot 1 and 2), plus noise suppression, auto gain, mic volume and wake word sensitivities. Set the slot 2 wake word to `no_wake_word` unless the user wants two. `preferred` means "the preferred pipeline".

The "voice assistant setup" wizard HA opens for a new satellite offers *Full local processing* / *Home Assistant Cloud*. Tell the user to **skip** it or pick anything: the pipeline is assigned via the select above. *Full local processing* would install Whisper/Piper add-ons they do not need.

Stale devices: an old Wyoming satellite entry (`config_entries/get` domain `wyoming`, title of the Pi, state `not_loaded`/`setup_retry`) can be deleted **after asking**: `$HA rest DELETE /api/config/config_entries/entry/<entry_id>`.
