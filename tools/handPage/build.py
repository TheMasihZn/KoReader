#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""The page on which the user writes the font: page.html with the list of tools/handSlots.py in it.   build.py <out.html>"""
import json
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent))
import handSlots  # noqa: E402
data = handSlots.slots_and_glyphs()
text = json.dumps({"groups": data["groups"], "slots": data["slots"]}, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c")
Path(sys.argv[1]).write_text((here / "page.html").read_text("utf-8").replace("@@SLOTS@@", text), "utf-8")
