#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""liveIpa — say something; when you stop, what you said comes back at once, in IPA.

Offline: the phone recognizer (Allosaurus) runs on this machine, so no internet and
no other model is needed. It waits until you finish speaking (a pause), then writes
the IPA of that utterance straight away, and appends it to today's .phonetics file
so everything said stays on record.

    pip install allosaurus sounddevice numpy
    python liveIpa.py                      # laptop microphone
    python liveIpa.py --languages pes,ita  # his languages, priority order

On the phone (Termux) the microphone comes through termux-api; this loop takes any
source of 16 kHz mono float samples (see utterances()).
"""
from __future__ import annotations

import argparse
import json
import sys
import tempfile
import time
import wave
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import languages  # noqa: E402

RATE = 16000
BLOCK = 480                     # 30 ms


def utterances(blocks, silence_db: float = -45.0, end_silence: float = 0.7, min_speech: float = 0.25):
    """Cuts a stream of sample blocks into utterances: speech that ends with a pause.
    Yields numpy arrays, one per utterance, as soon as the pause is long enough."""
    current, silent_for, spoken_for = [], 0.0, 0.0
    for block in blocks:
        block = np.asarray(block, dtype=np.float32)
        seconds = len(block) / RATE
        rms = float(np.sqrt(np.mean(block ** 2))) if len(block) else 0.0
        loud = 20 * np.log10(rms + 1e-12) > silence_db
        if loud:
            current.append(block)
            spoken_for += seconds
            silent_for = 0.0
        elif current:
            current.append(block)
            silent_for += seconds
            if silent_for >= end_silence:
                if spoken_for >= min_speech:
                    yield np.concatenate(current)
                current, silent_for, spoken_for = [], 0.0, 0.0
    if current and spoken_for >= min_speech:
        yield np.concatenate(current)


def writeWav(samples: np.ndarray, path: Path):
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((np.clip(samples, -1, 1) * 32767).astype(np.int16).tobytes())


def transcribe(samples: np.ndarray, recognize, lang: str) -> str:
    """IPA of one utterance (phones separated by spaces)."""
    with tempfile.TemporaryDirectory() as folder:
        wav = Path(folder) / "utterance.wav"
        writeWav(samples, wav)
        return " ".join(phone for _, _, phone in recognize(wav, lang))


def run(blocks, recognize, langs: list[str], log: Path | None, show=print):
    start = time.time()
    for n, samples in enumerate(utterances(blocks), start=1):
        ipa = transcribe(samples, recognize, langs[0])
        show(f"[{n}] /{ipa}/")
        if log:
            with log.open("a", encoding="utf-8") as f:
                f.write(json.dumps({"n": n, "t": round(time.time() - start, 2), "language": langs[0],
                                    "ipa": ipa, "seconds": round(len(samples) / RATE, 2)}, ensure_ascii=False) + "\n")


def microphone():
    import sounddevice as sd
    with sd.InputStream(samplerate=RATE, channels=1, blocksize=BLOCK, dtype="float32") as stream:
        while True:
            data, _ = stream.read(BLOCK)
            yield data[:, 0]


def main():
    parser = argparse.ArgumentParser(description="live speech → IPA, offline")
    parser.add_argument("--languages", help="comma list, priority order")
    args = parser.parse_args()
    from phonetics import allosaurusRecognizer
    langs = [c for c in (args.languages.split(",") if args.languages else languages.selected()) if c in languages.KNOWN]
    log = Path(time.strftime("%Y-%m-%d") + ".live.phonetics.jsonl")
    print("Listening. Speak; when you pause, the IPA appears. Ctrl+C to stop.")
    try:
        run(microphone(), allosaurusRecognizer(), langs, log)
    except KeyboardInterrupt:
        print(f"\nsaved in {log}")


if __name__ == "__main__":
    main()
