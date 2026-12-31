#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""A stand-in for Google Drive on this machine, for tools/windowTests/pieces.lua:  driveStandIn.py <port>

Speaks the part of Google's interface that apps/kos/drive.lua uses, slowly enough to watch and to pause. Over /test/ the test
puts files in (add?name=&size=&about=), takes the account back (revoke), breaks the next downloads off (cut?times=), makes them
fast or slow (speed?bytes=), and reads what happened (log).
"""
import hashlib, json, re, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse

port = int(sys.argv[1])
FOLDER = "application/vnd.google-apps.folder"
lock = threading.Lock()
files, log, state = {}, [], {"n": 0, "cut": 0, "bad": 0, "speed": 10**9, "good": True, "access": "key0"}
uploads = {}


def add(name, data=None, parent=None, **more):
    state["n"] += 1
    i = f"id{state['n']}"
    files[i] = {"id": i, "name": name, "parents": [parent or "root"], "data": data, "n": state["n"], **more}
    return i


def matches(f, q):
    for part in q.split(" and "):
        part = part.strip()
        if m := re.fullmatch(r"'(\w+)' in parents", part): ok = m[1] in f["parents"]
        elif m := re.fullmatch(r"mimeType(!?)='([^']*)'", part): ok = ((f["data"] is None) == (m[2] == FOLDER)) != bool(m[1])
        elif m := re.fullmatch(r"name='([^']*)'", part): ok = f["name"] == m[1]
        elif part == "trashed=false": ok = True
        elif part.startswith("properties has { key='unios'"): ok = True
        elif part == "value='packages' }": ok = f.get("mark") == "packages"
        else: raise ValueError(part)
        if not ok: return False
    return True


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass

    def reply(self, code, body=b"", **headers):
        if not isinstance(body, bytes): body = json.dumps(body).encode()
        self.send_response(code)
        for k, v in headers.items(): self.send_header(k.replace("_", "-"), v)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def body(self): return self.rfile.read(int(self.headers.get("Content-Length", 0)))
    def fine(self):
        if self.headers.get("Authorization") == "Bearer " + state["access"]: return True
        self.reply(401, {"error": "access"})

    def do_GET(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if u.path.startswith("/test/"): return self.test(u.path[6:], q)
        if not self.fine(): return
        if u.path == "/drive/v3/files":
            found = sorted((f for f in list(files.values()) if matches(f, q["q"])), key=lambda f: -f["n"])
            return self.reply(200, {"files": [{"id": f["id"], "name": f["name"], "parents": f["parents"], "ownedByMe": not f.get("foreign"), **({"size": str(len(f["data"])),
                "md5Checksum": hashlib.md5(f["data"]).hexdigest(), "description": f.get("about", "")} if f["data"] is not None else {})} for f in found]})
        f = files[unquote(u.path.rsplit("/", 1)[1])]
        data, start = f["data"], 0
        if m := re.fullmatch(r"bytes=(\d+)-", self.headers.get("Range", "")): start = int(m[1])
        log.append(f"get {f['name']} from {start}")
        if start and state["bad"] > 0: state["bad"] -= 1; return self.reply(503, b"busy " * 1000)
        self.send_response(206 if start else 200)
        self.send_header("Content-Length", str(len(data) - start)); self.send_header("Connection", "close"); self.end_headers()
        at, step = start, 8192
        cut = state["cut"] > 0
        if cut: state["cut"] -= 1
        while at < len(data):
            try: self.wfile.write(data[at:at + step]); self.wfile.flush()
            except OSError: log.append(f"left {f['name']} at {at}"); return
            at += step
            if cut and at - start >= len(data) // 4: self.connection.close(); return
            time.sleep(step / state["speed"])

    def do_POST(self): self.write()
    def do_PATCH(self): self.write()
    def do_PUT(self): self.write()

    def write(self):
        u = urlparse(self.path); data = self.body()
        if u.path == "/token":
            q = {k: v[0] for k, v in parse_qs(data.decode()).items()}
            log.append("token " + q["grant_type"])
            if q["client_id"] != "me.apps" or q["client_secret"] != "half-secret" or not state["good"] or \
                    q["grant_type"] == "authorization_code" and (q["code"] != "4/yes" or not q["code_verifier"]) or q["grant_type"] == "refresh_token" and q["refresh_token"] != "for ever":
                return self.reply(400, {"error": "invalid_grant"})
            return self.reply(200, {"access_token": state["access"], "expires_in": 3600, "refresh_token": "for ever"})
        if not self.fine(): return
        if u.path == "/drive/v3/files":
            o = json.loads(data)
            return self.reply(200, {"id": add(o["name"], None, (o.get("parents") or [None])[0], mark=(o.get("properties") or {}).get("unios"))})
        if self.command == "PUT":
            o = uploads.pop(u.path.rsplit("/", 1)[1])
            log.append(f"put {o['name']}")
            if o.get("id"): files[o["id"]]["data"] = data; return self.reply(200, {"id": o["id"]})
            return self.reply(200, {"id": add(o["name"], data, o["parents"][0], about=o.get("description", ""))})
        o = json.loads(data); i = u.path.rsplit("/", 1)[1]
        if self.command == "PATCH": o.update(id=i, name=files[i]["name"])
        uploads[str(len(uploads) + 1)] = o
        self.reply(200, b"", Location=f"http://127.0.0.1:{port}/session/{len(uploads)}")

    def test(self, what, q):
        with lock:
            packages = next((f["id"] for f in files.values() if f.get("mark") == "packages"), None)
            if what == "add":
                if not packages: packages = add("packages", None, add("Q"), mark="packages")
                add(q["name"], (q["name"].encode() + b"\n") * (int(q["size"]) // (len(q["name"]) + 1)), packages, about=q.get("about", ""))
            elif what == "settings":
                dot = add(".q", None, files[packages]["parents"][0]); add(q["name"], q["text"].encode(), add("settings", None, dot))
            elif what == "foreign": # a folder with the same mark that somebody else shared
                q_ = add("Q", foreign=True); p_ = add("packages", None, q_, mark="packages", foreign=True)
                add(q["name"], b"theirs\n" * 1000, p_); state["foreign"] = [q_, p_]
            elif what == "record":
                own = files[packages]["parents"][0]
                r = next((f["id"] for f in files.values() if f["name"] == "masterRecord"), None) or add("masterRecord", None, own)
                add(q["name"], q["text"].encode(), r)
            elif what == "cut": state["cut"] = int(q["times"]); state["bad"] = int(q.get("bad", 0))
            elif what == "speed": state["speed"] = int(q["bytes"])
            elif what == "revoke": state["good"] = False; state["access"] = "gone"
            self.reply(200, {"theirs": sorted(f["name"] for f in files.values() if set(f["parents"]) & set(state.get("foreign", []))), "log": log, "files": {f["name"]: (f["data"] or b"").decode("utf-8", "replace")[:3000] for f in files.values()}})


ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
