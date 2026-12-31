#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""IPA → Persian text: Masih's separate engine (he writes it; this is its frame).

The table below is a STARTER, written by Claude from the standard Persian IPA
values, so the pipeline runs end to end; Masih replaces or edits it. Persian
script leaves short vowels unwritten, so the starter drops æ e o (and writes
them only at the start of a word with ا); long vowels ɒː/ɒ, i, u are written
ا ی و. Several letters share one sound (s = س ص ث, z = ز ذ ض ظ, t = ت ط,
ɣ = غ ق, h = ه ح): the starter picks the most common letter; choosing the right
one needs a dictionary or a language model, which is his engine's job.

    python ipaToText.py recording.wav.phonetics      # prints the Persian text
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from phonetics import readPhonetics  # noqa: E402

STARTER = {
    "b": "ب", "p": "پ", "t": "ت", "d": "د", "k": "ک", "g": "گ", "ʔ": "ع",
    "tʃ": "چ", "dʒ": "ج", "f": "ف", "v": "و", "s": "س", "z": "ز", "ʃ": "ش", "ʒ": "ژ",
    "x": "خ", "χ": "خ", "ɣ": "غ", "q": "ق", "ɢ": "ق", "h": "ه", "m": "م", "n": "ن",
    "l": "ل", "r": "ر", "ɾ": "ر", "j": "ی",
    "ɒ": "ا", "ɑ": "ا", "ɒː": "ا", "ɑː": "ا", "i": "ی", "iː": "ی", "u": "و", "uː": "و",
    "æ": "", "a": "", "e": "", "ɛ": "", "o": "", "ɔ": "",
}
WORD_START_VOWEL = {"æ": "ا", "a": "ا", "e": "ا", "ɛ": "ا", "o": "ا", "ɔ": "ا", "ɒ": "آ", "ɑ": "آ", "i": "ای", "u": "او"}
PAUSE_SECONDS = 0.25       # a gap this long between phones counts as a space between words


def toText(phones: list[tuple[float, float, str]], table: dict = STARTER) -> str:
    out, last_end, word_start = [], None, True
    for start, duration, phone in phones:
        if last_end is not None and start - last_end >= PAUSE_SECONDS:
            out.append(" ")
            word_start = True
        letter = WORD_START_VOWEL.get(phone) if word_start and phone in WORD_START_VOWEL else table.get(phone, "")
        out.append(letter)
        word_start = False
        last_end = start + duration
    return "".join(out).strip()


def main():
    for path in sys.argv[1:]:
        header, by_lang = readPhonetics(Path(path).read_text(encoding="utf-8"))
        print(toText(by_lang.get("pes") or by_lang[header["default"]]))


if __name__ == "__main__":
    main()
