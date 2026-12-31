#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Speech → .phonetics: only the sounds, written in IPA (the script linguists use).

The recognizer hears phones, not words, and never writes English text. One pass
per selected language (highest priority first): each language's phone
inventory gives its own reading, and all of them are kept (no loss); the first
is the default. A separate engine (ipaToText.py, Masih's) turns IPA into
Persian text.

    python phonetics.py recording.wav            # → recording.wav.phonetics
    python phonetics.py recording.wav --languages pes,ita

Recognizer: Allosaurus (open source universal phone recognizer, IPA output,
per-language inventories):  pip install allosaurus   (needs PyTorch; the model
downloads once on first use).

.phonetics format (text, one header line of JSON, then one phone per line):
    {"type":"phonetics","source":"recording.wav","languages":["pes","eng"],"default":"pes"}
    pes	0.210	0.045	s
    pes	0.255	0.045	ɒ
    eng	0.210	0.045	s
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import languages  # noqa: E402


def allosaurusRecognizer():
    """recognize(wav_path, lang) -> [(start, duration, phone)] with Allosaurus."""
    # Allosaurus's model file predates PyTorch's newer safe loader; it comes from the
    # project's own release, so the old loader is allowed for it.
    import os
    os.environ.setdefault("TORCH_FORCE_NO_WEIGHTS_ONLY_LOAD", "1")
    from allosaurus.app import read_recognizer
    model = read_recognizer()

    def recognize(wav: Path, lang: str):
        out = model.recognize(str(wav), lang_id=lang, timestamp=True)
        phones = []
        for line in out.strip().splitlines():
            parts = line.split()
            if len(parts) == 3:
                phones.append((float(parts[0]), float(parts[1]), parts[2]))
        return phones
    return recognize


def toPhonetics(wav: Path, recognize, langs: list[str]) -> str:
    header = {"type": "phonetics", "source": wav.name, "languages": langs, "default": langs[0]}
    lines = [json.dumps(header, ensure_ascii=False)]
    for lang in langs:
        for start, duration, phone in recognize(wav, lang):
            lines.append(f"{lang}\t{start:.3f}\t{duration:.3f}\t{phone}")
    return "\n".join(lines) + "\n"


def readPhonetics(text: str) -> tuple[dict, dict[str, list[tuple[float, float, str]]]]:
    """Header and, per language, its phones in time order."""
    rows = text.strip().splitlines()
    header = json.loads(rows[0])
    by_lang: dict[str, list] = {}
    for row in rows[1:]:
        lang, start, duration, phone = row.split("\t")
        by_lang.setdefault(lang, []).append((float(start), float(duration), phone))
    return header, by_lang


def main():
    parser = argparse.ArgumentParser(description="speech → IPA (.phonetics), only his languages")
    parser.add_argument("audio", nargs="+", type=Path)
    parser.add_argument("--languages", help="comma list, priority order (default: his saved selection)")
    args = parser.parse_args()
    langs = [c for c in (args.languages.split(",") if args.languages else languages.selected()) if c in languages.KNOWN]
    recognize = allosaurusRecognizer()
    for wav in args.audio:
        target = wav.with_name(wav.name + ".phonetics")
        target.write_text(toPhonetics(wav, recognize, langs), encoding="utf-8")
        print(target)


if __name__ == "__main__":
    main()
