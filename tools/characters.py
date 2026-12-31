#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Makes the characters of UniOS out of what others built well (functions/characterSet.function):

    resources/icons/characters.csv        character,text,group,font   the words in Persian, English and Italian, as in icons.data.csv
    resources/icons/uniosCharacters.ttf   their outlines, each at its own Unicode address

    python3 tools/characters.py <folder>     needs: pip install fonttools brotli

<folder> holds these npm packages, unpacked (npm pack <name>; tar xzf …; one folder each):
    cldr-annotations-full             what each character is called in each language (Unicode CLDR, Unicode licence)
    unicode-emoji-json                the groups of the emoji (MIT)
    @fontsource/noto-emoji, noto-sans-symbols-2, noto-sans-symbols, noto-sans-math, noto-sans    the drawings (SIL Open Font Licence 1.1)
The groups are those of GNOME's program Characters, so what one knows from Linux is in the same place.
"""
import csv
import glob
import json
import sys
import unicodedata
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
LANGUAGES = ["fa", "en", "it"]
WORDS = 5  # of one language: the name and the most telling keywords
EMOJI = {"Smileys & Emotion": "people", "People & Body": "people", "Animals & Nature": "nature", "Food & Drink": "food",
         "Activities": "activities", "Travel & Places": "travel", "Objects": "objects", "Symbols": "symbols"}
ORDER = ["people", "nature", "food", "activities", "travel", "objects", "symbols", "punctuation", "arrows", "bullets",
         "pictures", "currency", "math", "letters"]
PICTURES = [(0x2300, 0x23FF), (0x2580, 0x25FF), (0x2600, 0x27BF), (0x2B00, 0x2BFF), (0x1F000, 0x1F0FF), (0x1F300, 0x1FAFF)]


def group_of(code):
    """The group of a character that is not an emoji, or None: not one of ours."""
    c = chr(code)
    kind, name = unicodedata.category(c), unicodedata.name(c, "")
    if not name or kind[0] in "CZM":
        return None
    if kind == "Sc":
        return "currency"
    if "BULLET" in name or code in (0xB7, 0x2023, 0x25E6, 0x2043, 0x25AA, 0x25AB, 0x25CF, 0x25CB, 0x25A0, 0x25A1, 0x25B6, 0x25C6, 0x25C7, 0x2756, 0x27A4, 0x2713, 0x2714):
        return "bullets"
    if "ARROW" in name and "ARROWHEAD" not in name:
        return "arrows"
    if 0x2000 <= code <= 0x206F and kind[0] == "P":
        return "punctuation"
    if kind == "Sm" or 0x2200 <= code <= 0x22FF or 0x2A00 <= code <= 0x2AFF:
        return "math"
    if 0x2100 <= code <= 0x214F:
        return "letters"
    if any(a <= code <= b for a, b in PICTURES):
        return "pictures"
    return None


def words(annotations, char, fallback):
    entry = annotations.get(char) or annotations.get(char + "\ufe0f")
    if not entry:
        return [fallback] if fallback else []
    out = []
    for word in entry.get("tts", []) + entry.get("default", []):
        word = word.replace(",", " ").replace("|", " ").replace('"', "").strip().lower()
        if word and word not in out:
            out.append(word)
    return out[:WORDS]


def main(folder):
    folder = Path(folder)

    def find(pattern):
        found = sorted(glob.glob(str(folder / "**" / pattern), recursive=True))
        assert found, f"{pattern} is not in {folder}"
        return found

    names = {l: json.loads(Path(find(f"cldr-annotations-full*/**/annotations/{l}/annotations.json")[0]).read_text("utf8"))["annotations"]["annotations"] for l in LANGUAGES}
    emoji = json.loads(Path(find("unicode-emoji-json*/**/data-by-emoji.json")[0]).read_text("utf8"))
    outline = {}  # code -> (font, glyph name)
    for family in ("noto-emoji-emoji", "noto-sans-symbols-2-*", "noto-sans-symbols-symbols", "noto-sans-symbols-extra", "noto-sans-math-math", "noto-sans-latin", "noto-sans-latin-ext", "noto-sans-extra"):
        for path in find(f"{family}-400-normal.woff2"):
            font = TTFont(path)
            for code, glyph in font.getBestCmap().items():
                outline.setdefault(code, (font, glyph))
    group = {}
    for text, e in emoji.items():
        plain = text.replace("\ufe0f", "")
        if len(plain) == 1 and e["group"] in EMOJI and ord(plain) > 0xFF:
            group[ord(plain)] = EMOJI[e["group"]]
    for code in outline:
        if code not in group:
            group[code] = group_of(code)
    place = {ord(t.replace("\ufe0f", "")): i for i, t in enumerate(emoji) if len(t.replace("\ufe0f", "")) == 1}
    codes = sorted((c for c in outline if group.get(c)), key=lambda c: (ORDER.index(group[c]), place.get(c, 1 << 20), c))

    glyphs, widths, cmap, rows = {".notdef": TTGlyphPen(None).glyph()}, {".notdef": (1000, 0)}, {}, []
    for code in codes:
        font, glyph = outline[code]
        gs, scale = font.getGlyphSet(), 1000 / font["head"].unitsPerEm
        record = DecomposingRecordingPen(gs)
        gs[glyph].draw(record)
        if not record.value:
            continue
        pen = TTGlyphPen(None)
        record.replay(TransformPen(pen, (scale, 0, 0, scale, 0, 0)))
        name = f"u{code:04X}"
        glyphs[name] = pen.glyph()
        widths[name] = (round(gs[glyph].width * scale), 0)
        cmap[code] = name
        english = unicodedata.name(chr(code), "").lower()
        cells = [(l.upper(), words(names[l], chr(code), english if l == "en" else None)) for l in LANGUAGES]
        rows.append([chr(code), ",".join(l + ":" + "|".join(w) for l, w in cells if w), group[code], f"U+{code:04X}"])

    build = FontBuilder(1000, isTTF=True)
    build.setupGlyphOrder(list(glyphs))
    build.setupCharacterMap(cmap)
    build.setupGlyf(glyphs)
    table = build.font["glyf"]
    build.setupHorizontalMetrics({n: (w, getattr(table[n], "xMin", 0) or 0) for n, (w, _) in widths.items()})
    build.setupHorizontalHeader(ascent=950, descent=-250)
    build.setupNameTable({"familyName": "UniOS Characters", "styleName": "Regular", "copyright": "Outlines: The Noto Project Authors, SIL Open Font License 1.1",
                          "licenseDescription": "SIL Open Font License 1.1", "licenseInfoURL": "https://openfontlicense.org"})
    build.setupOS2(sTypoAscender=950, sTypoDescender=-250, usWinAscent=950, usWinDescent=250)
    build.setupPost(keepGlyphNames=False)
    build.font["head"].created = build.font["head"].modified = 3818448000  # the same input gives the same file
    build.font.recalcTimestamp = False
    target = ROOT / "resources" / "icons"
    build.save(target / "uniosCharacters.ttf")
    with open(target / "characters.csv", "w", encoding="utf8", newline="") as f:
        out = csv.writer(f, lineterminator="\n")
        out.writerow(["character", "text", "group", "font"])
        out.writerows(rows)
    counts = {g: sum(1 for r in rows if r[2] == g) for g in ORDER}
    lacking = {l: sum(1 for r in rows if l.upper() + ":" not in r[1]) for l in LANGUAGES}
    print(len(rows), "characters", counts, "without a word:", lacking)


if __name__ == "__main__":
    main(sys.argv[1])
