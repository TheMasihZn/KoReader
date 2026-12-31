#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""The font of UniOS: is the file what is drawn, does Persian join, do formulas stand as masih asked?
    pip install fonttools skia-pathops uharfbuzz && python3 tests/kos/handfonttest.py"""
import subprocess
import sys
from pathlib import Path

import uharfbuzz as hb

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import handFont as H

failed = 0


def check(ok, what):
    global failed
    if not ok:
        failed += 1
        print("FAIL", what)


check(subprocess.run([sys.executable, str(ROOT / "tools/handFont.py"), "--check"]).returncode == 0, "the files are old")
for style in H.PENS:
    font = hb.Font(hb.Face(hb.Blob(H.path_of(style).read_bytes())))

    def shape(text):
        b = hb.Buffer()
        b.add_str(text)
        b.guess_segment_properties()
        hb.shape(font, b)
        return [font.glyph_to_string(i.codepoint) for i in b.glyph_infos], b.glyph_positions

    letters = "آابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهیئؤأءةيك"
    for text in (letters, "«۰۱۲۳۴۵۶۷۸۹»،؛؟٪", "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~",
                 "αβγδεθλμπρστφψωΓΔΘΛΠΣΦΨΩ∞→←↑↓⇒∂∫∇√∑∏∈≤≥≠≈±×÷−", "éèêëñüöäçåßÄÖÜŞşğİ"):
        for char in text:
            check(shape(char)[0] != [".notdef"], f"{style}: no {char}")
    for letter in letters:  # in the middle of a word every letter that joins to the left takes that form, and reaches both neighbours
        names = shape("ب" + letter + "ب")[0]
        if "medi" in H.BODY[H.LETTERS[letter][0]] and letter != "ة":
            check(names[1].endswith(".medi") and names[2].endswith(".init") and names[0].endswith(".fina"), f"{style}: {letter} does not join {names}")
        elif letter != "ء":
            check(names[1].endswith(".fina") and names[0] == "uni0628", f"{style}: {letter} joins to the left {names}")
    check(shape("سلام")[0][1].startswith("lamAlef"), "lam and alef are one")
    check(len(shape("می‌رود")[0]) == 6 and shape("می‌رود")[0][4].endswith(".fina"), "the half space separates")
glyphs, cmap, forms = H.drawn()
for name, (width, strokes) in glyphs.items():  # a joined end lies on the edge at the height of the line
    if name.endswith((".init", ".medi")):
        points = [s.split() for s in strokes]
        check(any(p[-2:] == ["0", "-4"] for p in points), f"{name} ends beside the line")
    if name.endswith((".fina", ".medi")):
        check(any(p[1:3] == [f"{width - (H.SIDE if name.endswith('.fina') else 0) + (H.SIDE if name.endswith('.fina') else 0):g}", "-4"] or p[-2:] == [f"{width:g}", "-4"] for p in map(str.split, strokes)), f"{name} begins beside the line")


def middle(char):
    ys = [float(v) for s in H.SIGNS[char][1] for v in [w for w in s.split() if w not in "MC"][1::2]]
    return (min(ys) + max(ys)) / 2


check(abs(middle("0") - middle("=")) < 0.6, "0 stands around the middle of =: %s %s" % (middle("0"), middle("=")))
check(H.SIGNS["∞"][0] / 2 >= H.LATIN["t"][0], "a loop of ∞ is as wide as a t")
print("failed:", failed)
sys.exit(failed > 0)
