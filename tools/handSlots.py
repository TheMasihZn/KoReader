#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""What the user has to write by hand so that the font of UniOS is in the user's own hand, and what each piece is used for.

As little writing as possible: a Persian letter is a body without dots; bodies are shared (ب پ ت ث, and ن ی inside a word), the
dots are set by themselves, and a form that joins to the right is made from the one that doesn't, except where it looks different.

    python3 tools/handSlots.py           writes frontend/apps/kos/handslots.lua
    python3 tools/handSlots.py --check   stops when that file is old

The file is a Lua table for apps/kos/handletters.lua; the page tools/handPage takes the same list from here.

{ slots:  [ { k: id, c: sign, n: name (FA), e: name (EN), g: group, d: [strokes of today's font], w: width, j: "l" "r" "lr" or "" } ],
  glyphs: { glyph: { s: slot, j: joins that have to be made, w: fixed width or none, m: 1 = no width,
                     b: [x0, y0, x1, y1] of today's body, x: [ { at: [x, y], d: [strokes around 0, 0] } ] } } }
Strokes are "M x y C ..." in the units of tools/handFont.py: the line is y = 0, y grows downwards, small letters are 50 high.
"""
import json
import re
import sys
import unicodedata

import handFont as H

FILE = H.ROOT / "frontend/apps/kos/handslots.lua"
GROUPS = [("formula", "فرمول بوت", "Boot formula"), ("persian", "فارسی", "Persian"), ("persianDigits", "رقم فارسی", "Persian figures"),
          ("small", "لاتین کوچک", "Small letters"), ("digits", "رقم", "Figures"), ("math", "ریاضی", "Mathematics"),
          ("capital", "لاتین بزرگ", "Capitals"), ("greek", "یونانی", "Greek"), ("signs", "نشانه‌ها", "Signs")]
FORMULA = "∴∞=→limt0"
NAMED = {"∴": ("در نتیجه", "therefore"), "∞": ("بی‌نهایت", "infinity"), "=": ("مساوی", "equals"), "→": ("به سمت", "towards"), "⇒": ("نتیجه می‌دهد", "implies"),
         "∫": ("انتگرال", "integral"), "∂": ("مشتق جزئی", "partial"), "√": ("رادیکال", "root"), "∑": ("جمع", "sum"), "∆": ("دلتا", "delta"), "∇": ("نابلا", "nabla"),
         "≈": ("تقریبا مساوی", "nearly equal"), "≠": ("نامساوی", "not equal"), "∈": ("عضو", "element of"), "∀": ("به ازای هر", "for all"), "∃": ("وجود دارد", "there is")}
FORM_FA = {"isol": "تنها", "init": "اول کلمه", "medi": "وسط کلمه", "fina": "آخر کلمه"}
FORM_EN = {"isol": "alone", "init": "first", "medi": "middle", "fina": "last"}
INIT = "بجسصعفکلمه"
OWN_JOINED = ["جfina", "جmedi", "عfina", "عmedi", "هfina", "هmedi", "یfina"]
SHARED = {("ن", "init"): "ب", ("ن", "medi"): "ب", ("ی", "init"): "ب", ("ی", "medi"): "ب", ("ق", "init"): "ف", ("ق", "medi"): "ف",
          ("ط", "init"): "ط", ("ط", "medi"): "ط"}


def key(char):
    return "u" + "".join(f"{ord(c):04X}" for c in char)


def box(strokes):
    """The box of the line itself, not of the points that bend it."""
    xs, ys = [], []
    for s in strokes:
        v = [float(w) for w in re.sub("[MC]", " ", s).split()]
        xs, ys, i = xs + [v[0]], ys + [v[1]], 0
        while i + 8 <= len(v):
            for t in (k / 12 for k in range(1, 13)):
                w = ((1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3)
                xs.append(sum(a * b for a, b in zip(w, v[i:i + 8:2])))
                ys.append(sum(a * b for a, b in zip(w, v[i + 1:i + 9:2])))
            i += 6
    return [round(v, 1) for v in (min(xs), min(ys), max(xs), max(ys))]


def extra(strokes):
    b = box(strokes)
    x, y = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
    return {"at": [round(x, 1), round(y, 1)], "d": [H.shift(s, -x, -y) for s in strokes]}


def group(char):
    if char in FORMULA:
        return "formula"
    if "۰" <= char <= "۹":
        return "persianDigits"
    if char.isascii() and char.isalpha() or char in "ıß":
        return "small" if char.islower() else "capital"
    if char.isascii() and char.isdigit():
        return "digits"
    if char in H.LATIN:
        return "greek"
    return "math" if unicodedata.category(char) == "Sm" or char in "∞·°" else "signs"


def slots_and_glyphs():
    slots, glyphs = [], {}
    order = [g[0] for g in GROUPS]
    signs = {**H.LATIN, **H.SIGNS}
    for char, (width, strokes) in signs.items():
        if char in "ıـ":
            continue
        if char == "\u2011":  # the same line as -
            glyphs[H.name_of(char)] = dict(s=key("-"), j="", b=box(strokes), x=[])
            continue
        fa, en = NAMED.get(char, (char, char))
        slots.append(dict(k=key(char), c=char, n=fa, e=en, g=group(char), d=strokes, w=width, j=""))
        glyphs[H.name_of(char)] = dict(s=key(char), j="", b=box(strokes), x=[], **({"w": 42} if width == 42 and (char.isdigit()) else {}))
    for body, by in H.BODY.items():
        if body == "لآ":
            continue
        for form in ("isol", "init", "medi", "fina"):
            if form not in by or not (form == "isol" or form == "init" and body in INIT or body + form in OWN_JOINED):
                continue
            used = [l for l, v in H.LETTERS.items() if SHARED.get((v[0], form), v[0]) == body and l not in "يىكةإأ" and l != "لآ"]
            slots.append(dict(k=f"b{key(body)[1:]}.{form}", c=body, n=f"{body} {FORM_FA[form]}", e=f"{body} {FORM_EN[form]}", g="persian", u=" ".join(used),
                              d=by[form][1], w=by[form][0], j={"isol": "", "init": "l", "medi": "lr", "fina": "r"}[form]))
    known = {s["k"] for s in slots}
    for letter, (body, above, below, sign) in H.LETTERS.items():
        for form, (width, strokes, up, down) in H.BODY[body].items():
            base = "لا" if body == "لآ" else body
            base = SHARED.get((base, form), base)
            slot, joins = f"b{key(base)[1:]}.{form}", ""
            if slot not in known:
                joins, slot = "r", f"b{key(base)[1:]}." + ("init" if form == "medi" and base != "ط" else "isol")
            if base == "ط" and form in ("init", "medi"):  # its foot reaches the next letter by itself
                slot, joins = "b0637.isol", "l" if form == "init" else "lr"
            count = {"ye": 2 if form in ("init", "medi") else 0}.get(below, below)
            more = []
            if above:
                more.append(extra(H.dots(above, *up, True)))
            if count:
                more.append(extra(H.dots(count, *down, False)))
            if sign == "gaf":
                x = up[0]
                more.append(extra([f"M {x + 19} -91 C {x + 5} -83 {x - 9} -76 {x - 20} -69"]))
            elif sign:
                more.append(extra([H.shift(H.HAMZA, *down) if sign == "below" else H.shift(sign, up[0], up[1] - (4 if sign == H.HAMZA else 0))]))
            glyphs[H.name_of(letter) + ("" if form == "isol" else "." + form)] = dict(
                s=slot, j=joins, b=box(strokes), x=more, f=[int(form in ("isol", "fina")), int(form in ("isol", "init"))])
    for code in list(range(0xC0, 0x180)) + [0x1E9E]:  # é is the user's e with a sign over it
        parts = unicodedata.normalize("NFD", chr(code))
        if len(parts) != 2 or parts[1] not in H.ACCENTS or parts[0] not in H.LATIN or parts[0] in "ij":
            continue
        width, strokes = H.LATIN[parts[0]]
        rise = 0 if parts[1] == "\u0327" else -26 if parts[0].isupper() else -34 if parts[0] in "bdfhklt" else 0
        glyphs[H.name_of(chr(code))] = dict(s=key(parts[0]), j="", b=box(strokes),
                                            x=[extra([H.shift(s, width / 2 - (3 if parts[0] in "adu" else 0), rise) for s in H.ACCENTS[parts[1]]])])
    slots.sort(key=lambda s: (order.index(s["g"]), FORMULA.find(s["c"])))
    return {"groups": [dict(id=a, n=b, e=c) for a, b, c in GROUPS], "slots": slots, "glyphs": glyphs}


def lua(v):
    if isinstance(v, dict):
        return "{" + ",".join((k if re.fullmatch("[A-Za-z]+", k) else f"[{json.dumps(k)}]") + "=" + lua(x) for k, x in v.items()) + "}"
    if isinstance(v, list):
        return "{" + ",".join(map(lua, v)) + "}"
    return json.dumps(v, ensure_ascii=False)


if __name__ == "__main__":
    data = slots_and_glyphs()
    text = "-- Made by tools/handSlots.py, which says what is what. Do not change it here.\nreturn { groups = {\n" + "".join(
        lua(g) + ",\n" for g in data["groups"]) + "}, slots = {\n" + "".join(lua(s) + ",\n" for s in data["slots"]) + "}, glyphs = {\n" + "".join(
        lua({k: v})[1:-1] + ",\n" for k, v in data["glyphs"].items()) + "} }\n"
    if "--check" in sys.argv:
        if not FILE.is_file() or FILE.read_text("utf-8") != text:
            sys.exit(f"{FILE} is old: run tools/handSlots.py")
    else:
        FILE.write_text(text, "utf-8")
        print(len(data["slots"]), "to write,", len(data["glyphs"]), "glyphs,", len(text), "bytes")
        for g in data["groups"]:
            print(g["e"], " ".join(s["c"] + (s["k"].split(".")[1] if "." in s["k"] else "") for s in data["slots"] if s["g"] == g["id"]))
