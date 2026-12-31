# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Stands in for the part of UniOS that keeps the connections of the cluster (cluster/Door.kt of the Android repository)."""
import http.server, json, os, sys

folder, looks = sys.argv[1], [0]
USED = {"حق": {"inputs": 60, "seconds": 1.5, "cpu": 1.4, "watts": 2}, "گوشی دوم": {"inputs": 40, "seconds": 1.2, "cpu": 1.1}}


class Door(http.server.BaseHTTPRequestHandler):
    def do(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.headers.get("X-Key") != "secret":
            return self.say(403, "no key")
        path = self.path.split("?")[0]
        asked = [path, json.loads(body or "null")]
        with open(folder + "/asked.jsonl", "a") as f:
            f.write(json.dumps(asked) + "\n")
        if path == "/nodes":
            self.say(200, [
                {"id": "a", "name": "حق", "self": True, "truth": True, "computes": True, "cores": 8, "room": 7, "memory": 12e9, "free": 6e9, "charging": "mains", "battery": 80},
                {"id": "b", "name": "گوشی دوم", "computes": True, "cores": 8, "room": 0, "charging": "wireless", "resources": ["GPS"], "may": ["work"]},
                {"id": "c", "name": "laptop", "error": "not near"}])
        elif path == "/map":
            looks[0] = 0
            self.say(200, {"job": 1})
        elif path == "/job":
            looks[0] += 1
            state = {"total": 100, "finished": 40, "done": looks[0] > 1, "used": USED, "lost": {}, "ms": 1600}
            self.say(200, dict(state, results=[1], answer=[["x", "y"], [1, 0.5], [2, 0.25]]) if looks[0] > 1 else state)
        elif path == "/tunnel":
            self.say(200, {"port": 40123, "secret": "ABCD"}) if asked[1]["to"] == "b" else self.say(400, "not near")
        elif path == "/arrived":
            os.remove(folder + "/arrived")
            self.say(200, [{"name": "dice-0123456789ab.zip", "sha256": "0123456789ab" + "0" * 52, "from": "b"}])
        else:
            self.say(200, {})

    do_GET = do_POST = do

    def say(self, code, answer):
        text = (answer if isinstance(answer, str) else json.dumps(answer)).encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(text)))
        self.end_headers()
        self.wfile.write(text)

    def log_message(self, *_):
        pass


os.makedirs(folder, exist_ok=True)
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Door)
with open(folder + "/door.json", "w") as f:
    json.dump({"port": server.server_port, "key": "secret"}, f)
server.serve_forever()
