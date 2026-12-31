#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""IPA → candidate words in his languages, and he chooses (stated by Masih, 2026-12-19).

The OS's AI understands only IPA. Which language a stretch of IPA belongs to is a
separate step: "these IPA characters can be this word in this language; with the
two characters before and after included, that word in another language you
speak: which one do you want?"

Lexicons: open pronunciation dictionaries (word<TAB>/ipa/), one per language, e.g.
open-dict-data/ipa-dict on GitHub (MIT): fa, en_US, ar … Download them once:
    python ipaWords.py --fetch            # into Q/lexicons/
    python ipaWords.py "s ɒ l ɒ m"        # candidates for a phone sequence
Italian and Turkish are not in ipa-dict: their lexicons are still to be found.
"""
from __future__ import annotations

import argparse
import os
import sys
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import languages  # noqa: E402

SOURCES = {   # Allosaurus language code → ipa-dict file
    "pes": "https://raw.githubusercontent.com/open-dict-data/ipa-dict/master/data/fa.txt",
    "eng": "https://raw.githubusercontent.com/open-dict-data/ipa-dict/master/data/en_US.txt",
    "arb": "https://raw.githubusercontent.com/open-dict-data/ipa-dict/master/data/ar.txt",
}

# [GUESS] small normalisation so a recognizer's phones and a dictionary's IPA meet:
# stress and syllable marks dropped, length dropped, ɑ and ɒ treated as one.
DROP = "ˈˌ.ː/ "
SAME = {"ɑ": "ɒ", "ɡ": "g", "ɾ": "r"}


def normalise(ipa: str) -> str:
    return "".join(SAME.get(c, c) for c in ipa if c not in DROP)


def lexiconFolder(q_root=None) -> Path:
    return languages.settingsPath(q_root).parent.parent / "lexicons"


def fetch(q_root=None) -> list[Path]:
    folder = lexiconFolder(q_root)
    folder.mkdir(parents=True, exist_ok=True)
    out = []
    for lang, url in SOURCES.items():
        target = folder / f"{lang}.lexicon.tsv"
        urllib.request.urlretrieve(url, target)
        out.append(target)
    return out


class Lexicons:
    def __init__(self):
        self.index: dict[str, list[tuple[str, str]]] = {}   # normalised IPA → [(language, word)]
        self.longest = 0

    def add(self, lang: str, text: str):
        for line in text.splitlines():
            if "\t" not in line:
                continue
            word, ipas = line.split("\t", 1)
            for ipa in ipas.split(","):
                key = normalise(ipa.strip())
                if key:
                    self.index.setdefault(key, []).append((lang, word))
                    self.longest = max(self.longest, len(key))

    @classmethod
    def load(cls, langs: list[str], q_root=None):
        lex = cls()
        for lang in langs:
            path = lexiconFolder(q_root) / f"{lang}.lexicon.tsv"
            if path.exists():
                lex.add(lang, path.read_text(encoding="utf-8"))
        return lex

    def lookup(self, ipa: str) -> list[tuple[str, str]]:
        return self.index.get(normalise(ipa), [])


def candidates(phones: list[str], start: int, end: int, lex: Lexicons, langs: list[str], context: int = 2):
    """Words for phones[start:end], and for the same stretch widened by up to `context`
    phones on each side. Ordered by his language priority, then by how little was widened."""
    rank = {lang: i for i, lang in enumerate(langs)}
    found = []
    for before in range(context + 1):
        for after in range(context + 1):
            a, b = start - before, end + after
            if a < 0 or b > len(phones):
                continue
            span = "".join(phones[a:b])
            for lang, word in lex.lookup(span):
                if lang in rank:
                    found.append({"language": lang, "word": word, "ipa": span, "from": a, "to": b,
                                  "widened": before + after})
    found.sort(key=lambda c: (rank[c["language"]], c["widened"], c["from"]))
    seen, unique = set(), []
    for c in found:
        key = (c["language"], c["word"], c["from"], c["to"])
        if key not in seen:
            seen.add(key)
            unique.append(c)
    return unique


def everyChoice(phones: list[str], lex: Lexicons, langs: list[str], context: int = 2):
    """At every position, every word that starts there (for the UI: he picks)."""
    choices = []
    for start in range(len(phones)):
        for end in range(start + 1, len(phones) + 1):
            if len(normalise("".join(phones[start:end]))) > lex.longest:
                break
            for c in candidates(phones, start, end, lex, langs, context=0):
                choices.append(c)
    return choices


def main():
    parser = argparse.ArgumentParser(description="IPA → candidate words in his languages")
    parser.add_argument("phones", nargs="?", help='space-separated phones, e.g. "s ɒ l ɒ m"')
    parser.add_argument("--fetch", action="store_true", help="download the lexicons into Q/lexicons")
    args = parser.parse_args()
    if args.fetch:
        for p in fetch():
            print(p)
        return
    langs = languages.selected()
    lex = Lexicons.load(langs)
    phones = (args.phones or "").split()
    for c in everyChoice(phones, lex, langs):
        print(f'{c["language"]}\t{c["word"]}\t{c["ipa"]}\tphones {c["from"]}–{c["to"]}')


if __name__ == "__main__":
    main()
