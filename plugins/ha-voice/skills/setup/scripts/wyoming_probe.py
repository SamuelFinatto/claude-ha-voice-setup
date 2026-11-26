#!/usr/bin/env python3
"""Probe a Wyoming STT/TTS server (stdlib only).

Usage:
  wyoming_probe.py HOST PORT [--text "Hello"] [--lang pt] [--voice NAME] [--save out.raw]

Steps: describe -> synthesize text -> send the synthesized audio back to STT.
Prints the advertised models/voices, the TTS audio format, and the transcript.
Exit code 0 only if TTS produced audio and STT returned a non-empty transcript.
"""
import argparse
import json
import socket
import sys


def send(sock, typ, data=None, payload=b""):
    d = json.dumps(data or {}).encode()
    hdr = {"type": typ, "data_length": len(d)}
    if payload:
        hdr["payload_length"] = len(payload)
    sock.sendall(json.dumps(hdr).encode() + b"\n" + d + payload)


def recv(f):
    line = f.readline()
    if not line:
        return None
    hdr = json.loads(line)
    data = hdr.get("data") or {}
    if hdr.get("data_length"):
        data.update(json.loads(f.read(hdr["data_length"])))
    payload = f.read(hdr["payload_length"]) if hdr.get("payload_length") else b""
    return hdr["type"], data, payload


def conn(host, port):
    s = socket.create_connection((host, port), timeout=90)
    return s, s.makefile("rb")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("host")
    ap.add_argument("port", type=int)
    ap.add_argument("--text", default="Olá! Este é um teste do assistente de voz.")
    ap.add_argument("--lang", default=None)
    ap.add_argument("--voice", default=None)
    ap.add_argument("--save", default=None, help="save raw TTS PCM here")
    a = ap.parse_args()

    s, f = conn(a.host, a.port)
    send(s, "describe")
    _, info, _ = recv(f)
    for prog in info.get("asr", []):
        for m in prog.get("models", []):
            print(f"STT model: {m['name']} languages={m.get('languages')}")
    for prog in info.get("tts", []):
        voices = [v["name"] for v in prog.get("voices", [])]
        print(f"TTS program: {prog.get('name')} voices={voices}")
    s.close()

    s, f = conn(a.host, a.port)
    req = {"text": a.text}
    if a.voice:
        req["voice"] = {"name": a.voice}
    send(s, "synthesize", req)
    audio, fmt = b"", None
    while True:
        r = recv(f)
        if r is None:
            break
        t, d, pl = r
        if t == "audio-start":
            fmt = d
        elif t == "audio-chunk":
            audio += pl
        elif t == "error":
            print(f"TTS ERROR: {d}")
            return 2
        if t == "audio-stop":
            break
    s.close()
    if not audio or not fmt:
        print("TTS FAILED: no audio returned")
        return 2
    secs = len(audio) / (fmt["rate"] * fmt["width"] * fmt["channels"])
    print(f"TTS OK: rate={fmt['rate']} width={fmt['width']} channels={fmt['channels']} seconds={secs:.1f}")
    if a.save:
        with open(a.save, "wb") as out:
            out.write(audio)
        print(f"Saved raw PCM to {a.save}")

    s, f = conn(a.host, a.port)
    send(s, "transcribe", {"language": a.lang} if a.lang else {})
    af = {"rate": fmt["rate"], "width": fmt["width"], "channels": fmt["channels"]}
    send(s, "audio-start", af)
    for i in range(0, len(audio), 4096):
        send(s, "audio-chunk", af, audio[i : i + 4096])
    send(s, "audio-stop")
    text = None
    while True:
        r = recv(f)
        if r is None:
            break
        t, d, _ = r
        if t == "transcript":
            text = d.get("text", "")
            break
        if t == "error":
            print(f"STT ERROR: {d}")
            return 3
    s.close()
    print(f"STT transcript: {text!r}")
    return 0 if text and text.strip() else 3


if __name__ == "__main__":
    sys.exit(main())
