# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# A model for tests: it reads for a while, then writes its answer word by word, as llama.cpp's server does.
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

WORDS = ("Light is what the eye sees when something very small and very fast arrives. " * 5 + "It goes on until the end.").split(" ")


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def piece(self, data):
        self.wfile.write(b"%x\r\n%s\r\n" % (len(data), data))
        self.wfile.flush()

    def log_message(self, *_): pass

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()
        try:
            time.sleep(1.2)
            for i, w in enumerate(WORDS):
                data = {"choices": [{"delta": {"content": ("" if i == 0 else " ") + w}}]}
                self.piece(b"data: " + json.dumps(data).encode() + b"\n\n")
                time.sleep(0.08)
            self.piece(b"data: [DONE]\n\n")
            self.piece(b"")
        except (BrokenPipeError, ConnectionResetError):
            pass


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
