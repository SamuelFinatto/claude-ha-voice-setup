#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["websockets>=12"]
# ///
"""Small Home Assistant API helper for the ha-voice setup skill.

The token is read from a file and never printed.

Config (first match wins):
  HA_URL        env var, else ~/.config/ha-voice-setup/ha_url
  HA_TOKEN_FILE env var, else ~/.config/ha-voice-setup/ha_token

Usage:
  ha.py check                          # validate URL + token, print HA/Supervisor info
  ha.py rest GET  /api/states
  ha.py rest POST /api/config/config_entries/flow '{"handler":"wyoming"}'
  ha.py ws '[{"type":"assist_pipeline/pipeline/list"}]'      # list of commands, ids added
  ha.py sup GET /addons                # Supervisor API (HAOS / Supervised only)
  ha.py sup POST /store/repositories '{"repository":"https://github.com/..."}'
  ha.py entities <substring>           # entity_id = state, for entities matching substring
  ha.py say "<text>" [agent_id] [conversation_id]   # test a conversation agent

Secrets: inside any JSON argument, the string "{{file:PATH}}" is replaced by the
(stripped) content of PATH, e.g. {"api_key": "{{file:~/.config/ha-voice-setup/openrouter_key}}"}.
Every output is scrubbed: contents of the token file and of any file used this way
(plus ~/.config/ha-voice-setup/openrouter_key) are replaced by "***".
"""
import asyncio
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

CFG = Path.home() / ".config" / "ha-voice-setup"
SECRETS: set[str] = set()


def _remember_secret_file(path):
    try:
        v = Path(path).expanduser().read_text().strip()
    except OSError:
        return None
    if len(v) >= 8:
        SECRETS.add(v)
    return v


_remember_secret_file(CFG / "openrouter_key")


def load_json_arg(s):
    """Parse a JSON CLI argument, substituting {{file:PATH}} with the file content."""
    def sub(m):
        v = _remember_secret_file(m.group(1))
        if v is None:
            sys.exit(f"Secret file not found: {m.group(1)}")
        return json.dumps(v)[1:-1]  # JSON-escaped, without quotes
    return json.loads(re.sub(r"\{\{file:([^}]+)\}\}", sub, s))


def scrub(text):
    for s in SECRETS:
        text = text.replace(s, "***")
    return text


def _cfg():
    url = os.environ.get("HA_URL")
    if not url and (CFG / "ha_url").exists():
        url = (CFG / "ha_url").read_text().strip()
    if not url:
        sys.exit(f"HA URL not set: export HA_URL or write it to {CFG / 'ha_url'}")
    tok_file = Path(os.environ.get("HA_TOKEN_FILE") or CFG / "ha_token").expanduser()
    if not tok_file.exists():
        sys.exit(f"Token file not found: {tok_file}")
    tok = _remember_secret_file(tok_file)
    if not tok:
        sys.exit(f"Token file is empty: {tok_file}")
    return url.rstrip("/"), tok


def rest(method, path, body=None, timeout=60):
    url, tok = _cfg()
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url + path, data=data, method=method.upper())
    req.add_header("Authorization", f"Bearer {tok}")
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode()
            status = r.status
    except urllib.error.HTTPError as e:
        raw, status = e.read().decode(errors="replace"), e.code
    try:
        return status, json.loads(raw) if raw else None
    except json.JSONDecodeError:
        return status, raw


async def _ws(cmds, timeout=600):
    import websockets

    url, tok = _cfg()
    wsurl = url.replace("https://", "wss://").replace("http://", "ws://") + "/api/websocket"
    out = []
    async with websockets.connect(wsurl, max_size=None) as ws:
        await ws.recv()
        await ws.send(json.dumps({"type": "auth", "access_token": tok}))
        r = json.loads(await ws.recv())
        if r.get("type") != "auth_ok":
            sys.exit("Authentication failed: token invalid or expired")
        for i, c in enumerate(cmds, 1):
            c = dict(c, id=i)
            await ws.send(json.dumps(c))
            while True:
                m = json.loads(await asyncio.wait_for(ws.recv(), timeout))
                if m.get("id") == i and m.get("type") == "result":
                    out.append(m.get("result") if m.get("success") else {"error": m.get("error")})
                    break
    return out


def ws(cmds, timeout=600):
    return asyncio.run(_ws(cmds, timeout))


def sup(method, endpoint, data=None, timeout=900):
    cmd = {"type": "supervisor/api", "endpoint": endpoint, "method": method.lower()}
    if data is not None:
        cmd["data"] = data
    if method.upper() != "GET":
        cmd["timeout"] = None  # installs/pulls can take minutes
    return ws([cmd], timeout)[0]


SECRET_KEY_RE = re.compile(r"(api_?key|token|password|secret)", re.IGNORECASE)


def redact(obj):
    """Mask values of secret-looking fields (api_key, *_token, password, ...)."""
    if isinstance(obj, dict):
        return {k: ("***" if SECRET_KEY_RE.search(str(k)) and isinstance(v, str) and v else redact(v)) for k, v in obj.items()}
    if isinstance(obj, list):
        return [redact(v) for v in obj]
    return obj


def p(obj):
    print(scrub(obj if isinstance(obj, str) else json.dumps(redact(obj), ensure_ascii=False, indent=1)))


def main(argv):
    if not argv:
        print(__doc__)
        return 1
    cmd, args = argv[0], argv[1:]
    if cmd == "check":
        status, body = rest("GET", "/api/")
        if status != 200:
            p(f"FAIL: GET /api/ -> {status} {body}")
            return 2
        cfg = ws([{"type": "get_config"}])[0]
        info = {
            "ok": True,
            "version": cfg.get("version"),
            "language": cfg.get("language"),
            "location_name": cfg.get("location_name"),
            "has_supervisor": "hassio" in (cfg.get("components") or []),
        }
        if info["has_supervisor"]:
            s = sup("GET", "/info")
            info["supervisor"] = {k: s.get(k) for k in ("supervisor", "hassos", "arch", "machine")} if isinstance(s, dict) else s
        p(info)
    elif cmd == "rest":
        body = load_json_arg(args[2]) if len(args) > 2 else None
        status, res = rest(args[0], args[1], body)
        print(f"HTTP {status}")
        p(res)
        return 0 if status < 400 else 3
    elif cmd == "ws":
        p(ws(load_json_arg(args[0])))
    elif cmd == "sup":
        data = load_json_arg(args[2]) if len(args) > 2 else None
        p(sup(args[0], args[1], data))
    elif cmd == "entities":
        _, states = rest("GET", "/api/states")
        q = args[0] if args else ""
        for s in states:
            if q in s["entity_id"]:
                extra = s["attributes"].get("options") if s["entity_id"].startswith("select.") else ""
                p(f'{s["entity_id"]} = {s["state"]} {extra or ""}')
    elif cmd == "say":
        c = {"type": "conversation/process", "text": args[0]}
        if len(args) > 1 and args[1]:
            c["agent_id"] = args[1]
        if len(args) > 2 and args[2]:
            c["conversation_id"] = args[2]
        r = ws([c])[0]
        if "error" in r:
            p(r)
            return 3
        speech = r["response"]["speech"].get("plain", {}).get("speech", "")
        p(f"continue_conversation={r.get('continue_conversation')} conversation_id={r.get('conversation_id')}\n{speech}")
    else:
        print(__doc__)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
