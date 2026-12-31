#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""
zorin_host.py — Zorin OS / Linux / Windows Desktop Screen & Touch-Transfer Host for UniOS.

Allows any Android phone/tablet running UniOS (`plugins/zorinremote.koplugin`) to:
  1. See the live computer desktop screen inside UniOS (`GET /frame.png`, `GET /status`).
  2. Control the computer via normalized touch transfer (`POST /input`: tap, right_click,
     double_click, drag, scroll, UTF-8 text, and keyboard keys).
  3. Auto-publish `Q/zorin/host.json` into the entangled Q folder so phones discover the PC IP.

Backends supported automatically with zero mandatory pip packages:
  * Zorin OS / Ubuntu / Linux (X11 & Wayland):
      - Screen capture: `grim` (Wayland), `gnome-screenshot`, `scrot`, `import` (ImageMagick), or `PIL.ImageGrab`
      - Input injection: `xdotool` (X11/XWayland) or `ydotool` (Wayland)
  * Windows:
      - Screen capture: `PIL.ImageGrab` or pure-stdlib 24-bit PNG fallback
      - Input injection: pure-stdlib `ctypes.windll.user32` (`SetCursorPos`, `mouse_event`, `keybd_event`)
"""

import argparse
import ctypes
import io
import json
import os
import platform
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse


def detect_lan_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def get_screen_size():
    if platform.system() == "Windows":
        user32 = ctypes.windll.user32
        try:
            user32.SetProcessDPIAware()
        except Exception:
            pass
        return int(user32.GetSystemMetrics(0)), int(user32.GetSystemMetrics(1))
    if shutil.which("xdpyinfo"):
        try:
            out = subprocess.check_output(["xdpyinfo"], text=True, stderr=subprocess.DEVNULL)
            for line in out.splitlines():
                if "dimensions:" in line:
                    dims = line.split("dimensions:")[1].strip().split()[0]
                    w, h = dims.split("x")
                    return int(w), int(h)
        except Exception:
            pass
    return 1920, 1080


def encode_minimal_png(w: int, h: int, rgb_bytes: bytes) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw_rows = bytearray()
    stride = w * 3
    for y in range(h):
        raw_rows.append(0)
        raw_rows.extend(rgb_bytes[y * stride : (y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw_rows), 6)) + chunk(b"IEND", b"")


def capture_screen_png(max_w: int = 960) -> bytes:
    # 1. Pillow ImageGrab if installed (fast cross-platform)
    try:
        from PIL import ImageGrab  # type: ignore

        img = ImageGrab.grab()
        if img.width > max_w > 0:
            ratio = max_w / float(img.width)
            img = img.resize((max_w, max(1, int(img.height * ratio))))
        buf = io.BytesIO()
        img.save(buf, format="PNG", optimize=True)
        return buf.getvalue()
    except Exception:
        pass

    # 2. Zorin / Linux CLI screen grabbers (Wayland grim, GNOME screenshot, scrot, ImageMagick)
    if platform.system() != "Windows":
        tmp = os.path.join(tempfile.gettempdir(), f"kos_zorin_{os.getpid()}.png")
        cmds = [
            ["grim", tmp],
            ["gnome-screenshot", "-f", tmp],
            ["scrot", "-o", tmp],
            ["import", "-window", "root", tmp],
        ]
        for cmd in cmds:
            if shutil.which(cmd[0]):
                try:
                    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
                    if os.path.isfile(tmp):
                        with open(tmp, "rb") as f:
                            data = f.read()
                        try:
                            os.remove(tmp)
                        except OSError:
                            pass
                        return data
                except Exception:
                    pass

    # 3. Deterministic Institutional-Gray status card PNG fallback (headless / locked display)
    w, h = 320, 180
    buf = bytearray(w * h * 3)
    for y in range(h):
        shade = 20 + (y * 18) // h
        for x in range(w):
            val = 90 if (x % 40 == 0 or y % 40 == 0) else shade
            idx = (y * w + x) * 3
            buf[idx] = val
            buf[idx + 1] = val
            buf[idx + 2] = min(255, val + 4)
    return encode_minimal_png(w, h, bytes(buf))


def inject_input(ev: dict, screen_w: int, screen_h: int) -> dict:
    kind = str(ev.get("kind", "tap"))
    x = max(0, min(screen_w - 1, int(round(float(ev.get("u", 0.5)) * screen_w))))
    y = max(0, min(screen_h - 1, int(round(float(ev.get("v", 0.5)) * screen_h))))

    if platform.system() == "Windows":
        u32 = ctypes.windll.user32
        MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP = 0x0002, 0x0004
        MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP = 0x0008, 0x0010
        MOUSEEVENTF_WHEEL = 0x0800
        if kind in ("tap", "right_click", "double_click"):
            u32.SetCursorPos(x, y)
            if kind == "right_click":
                u32.mouse_event(MOUSEEVENTF_RIGHTDOWN | MOUSEEVENTF_RIGHTUP, 0, 0, 0, 0)
            elif kind == "double_click":
                u32.mouse_event(MOUSEEVENTF_LEFTDOWN | MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
                u32.mouse_event(MOUSEEVENTF_LEFTDOWN | MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
            else:
                u32.mouse_event(MOUSEEVENTF_LEFTDOWN | MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
        elif kind == "drag":
            x2 = max(0, min(screen_w - 1, int(round(float(ev.get("u2", 0.5)) * screen_w))))
            y2 = max(0, min(screen_h - 1, int(round(float(ev.get("v2", 0.5)) * screen_h))))
            u32.SetCursorPos(x, y)
            u32.mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
            u32.SetCursorPos(x2, y2)
            u32.mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
        elif kind == "scroll":
            dy = int(ev.get("dy", -120))
            u32.mouse_event(MOUSEEVENTF_WHEEL, 0, 0, dy, 0)
        return {"ok": True, "backend": "win32", "kind": kind, "x": x, "y": y}

    # Zorin OS / Linux: xdotool (X11/XWayland) or ydotool (Wayland)
    if shutil.which("xdotool"):
        if kind == "tap":
            subprocess.run(["xdotool", "mousemove", str(x), str(y), "click", "1"], check=False)
        elif kind == "right_click":
            subprocess.run(["xdotool", "mousemove", str(x), str(y), "click", "3"], check=False)
        elif kind == "double_click":
            subprocess.run(["xdotool", "mousemove", str(x), str(y), "click", "--repeat", "2", "1"], check=False)
        elif kind == "drag":
            x2 = max(0, min(screen_w - 1, int(round(float(ev.get("u2", 0.5)) * screen_w))))
            y2 = max(0, min(screen_h - 1, int(round(float(ev.get("v2", 0.5)) * screen_h))))
            subprocess.run(["xdotool", "mousemove", str(x), str(y), "mousedown", "1", "mousemove", str(x2), str(y2), "mouseup", "1"], check=False)
        elif kind == "scroll":
            btn = "4" if int(ev.get("dy", -1)) > 0 else "5"
            subprocess.run(["xdotool", "click", btn], check=False)
        elif kind == "text" and ev.get("text"):
            subprocess.run(["xdotool", "type", "--clearmodifiers", "--", str(ev["text"])], check=False)
        elif kind == "key" and ev.get("key"):
            subprocess.run(["xdotool", "key", str(ev["key"])], check=False)
        return {"ok": True, "backend": "xdotool", "kind": kind, "x": x, "y": y}

    if shutil.which("ydotool"):
        if kind in ("tap", "right_click"):
            btn = "0xC1" if kind == "right_click" else "0xC0"
            subprocess.run(["ydotool", "mousemove", "--absolute", "-x", str(x), "-y", str(y)], check=False)
            subprocess.run(["ydotool", "click", btn], check=False)
        elif kind == "text" and ev.get("text"):
            subprocess.run(["ydotool", "type", "--", str(ev["text"])], check=False)
        return {"ok": True, "backend": "ydotool", "kind": kind, "x": x, "y": y}

    return {"ok": False, "error": "install xdotool or ydotool on Zorin/Linux", "kind": kind}


class ZorinHandler(BaseHTTPRequestHandler):
    token = ""

    def log_message(self, fmt, *args):
        return

    def _send_json(self, code: int, obj: dict):
        raw = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path == "/status":
            sw, sh = get_screen_size()
            self._send_json(200, {"ok": True, "os": platform.system(), "screen_w": sw, "screen_h": sh})
            return
        if parsed.path == "/frame.png":
            qs = parse_qs(parsed.query)
            max_w = int(qs.get("max_w", ["960"])[0])
            png = capture_screen_png(max_w=max_w)
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(png)))
            self.end_headers()
            self.wfile.write(png)
            return
        self._send_json(404, {"error": "not found"})

    def do_POST(self):
        if self.token and self.headers.get("X-Zorin-Token", "") != self.token:
            self._send_json(403, {"error": "invalid token"})
            return
        if self.path != "/input":
            self._send_json(404, {"error": "not found"})
            return
        n = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(n).decode("utf-8", errors="replace")
        ev = json.loads(body) if body else {}
        sw, sh = get_screen_size()
        res = inject_input(ev, sw, sh)
        self._send_json(200, res)


def main():
    ap = argparse.ArgumentParser(description="Zorin / Desktop Touch-Transfer Host for UniOS")
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8794)
    ap.add_argument("--token", default="")
    ap.add_argument("--q-dir", default="D:/Q" if os.path.isdir("D:/Q") else os.path.expanduser("~/Q"))
    args = ap.parse_args()

    ZorinHandler.token = args.token
    ip = detect_lan_ip()
    sw, sh = get_screen_size()
    if args.q_dir:
        zdir = os.path.join(args.q_dir, "zorin")
        os.makedirs(zdir, exist_ok=True)
        with open(os.path.join(zdir, "host.json"), "w", encoding="utf-8") as f:
            json.dump({"host": ip, "port": args.port, "token": args.token, "screen_w": sw, "screen_h": sh}, f, indent=2)

    srv = ThreadingHTTPServer((args.bind, args.port), ZorinHandler)
    print(f"Zorin Touch-Transfer Host listening on http://{ip}:{args.port} ({sw}x{sh})")
    srv.serve_forever()


if __name__ == "__main__":
    main()
