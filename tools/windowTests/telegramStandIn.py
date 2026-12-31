#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""A stand-in for Telegram's bot API on this machine, for tools/windowTests/telegram.lua.

telegramStandIn.py <port>. The test drives it over /test/: update, code, fail; each answers with all calls so far.
Holds getUpdates open like Telegram does.
"""
import json, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN = "123456789:AAstandInKeyForTheTests_0123456789"
port = int(sys.argv[1])
lock = threading.Lock()
updates, calls, state = [], [], {"offset": 0, "fail": 0}


def fill(v, last):
    """"$b1" in the script: the first button of the newest message with buttons."""
    if isinstance(v, dict):
        return {k: fill(x, last) for k, x in v.items()}
    if v == "$now":
        return int(time.time())
    if v == "$code":
        return state.get("code", "")
    if isinstance(v, str) and v.startswith("$b"):
        flat = [b for row in last for b in row]
        return flat[int(v[2:]) - 1]["callback_data"] if len(flat) >= int(v[2:]) else "none"
    return v


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def reply(self, code, body, kind="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/file/bot" + TOKEN + "/documents/note.txt":
            return self.reply(200, b"a file from Telegram", "text/plain")
        if self.path == "/file/bot" + TOKEN + "/voice/file_1.oga":
            return self.reply(200, b"OggS a voice from Telegram", "audio/ogg")
        if self.path.startswith("/test/"):  # the test itself: a new update, a code, trouble
            _, _, what, value = self.path.split("/", 3)
            from urllib.parse import unquote
            value = unquote(value)
            with lock:
                if what == "update":
                    u = fill(json.loads(value), state.get("buttons", []))
                    u["update_id"] = 1000 + len(updates)
                    updates.append(u)
                elif what == "code":
                    state["code"] = value
                elif what == "fail":
                    state["fail"] = int(value)
                return self.reply(200, json.dumps(calls).encode())
        self.reply(404, b'{"ok":false}')

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        head, _, method = self.path.rpartition("/")
        if head != "/bot" + TOKEN:
            return self.reply(401, b'{"ok":false,"error_code":401,"description":"Unauthorized"}')
        if self.headers["Content-Type"].startswith("application/json"):
            p = json.loads(raw)
        else:
            p = {"picture": b"\x89PNG" in raw, "bytes": len(raw), "chat_id": b'name="chat_id"' in raw}
        if state["fail"]:
            code, state["fail"] = state["fail"], 0
            extra = {"parameters": {"retry_after": 1}} if code == 429 else {}
            return self.reply(code, json.dumps({"ok": False, "error_code": code, **extra}).encode())
        if method == "getUpdates":
            until = time.time() + min(p.get("timeout", 0), 5)
            while True:
                with lock:
                    state["offset"] = max(state["offset"], p.get("offset", 0))
                    new = [u for u in updates if u["update_id"] >= p.get("offset", 0)]
                if new or time.time() > until:
                    return self.reply(200, json.dumps({"ok": True, "result": new}).encode())
                time.sleep(0.05)
        with lock:
            calls.append({"method": method, "params": p})
            if isinstance(p.get("reply_markup"), dict):
                state["buttons"] = p["reply_markup"]["inline_keyboard"]
        result = {"getMe": {"id": 123456789, "is_bot": True, "username": "unios_test_bot"},
                  "getFile": {"file_id": "f1", "file_path": "voice/file_1.oga" if p.get("file_id") == "v1" else "documents/note.txt"}}.get(method, {"message_id": len(calls)})
        self.reply(200, json.dumps({"ok": True, "result": result}).encode())


ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
