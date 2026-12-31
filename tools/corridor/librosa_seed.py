#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""
Sandboxed Librosa / NumPy Fourier-Seed Generator for UniOS.

Computes perceptual Fourier descriptors (spectral centroid, onset flux, flatness,
harmonic-to-percussive ratio, dominant eigen-phase, and 6th-power bloom envelope)
from an audio file or PCM stream using `librosa` (falling back cleanly to pure
`numpy` / Python `math` FFT if librosa is not installed in the sandbox), and writes
only the compact generative artistic seed JSON to `Q/voice/fourier-seed.json`
for global OS-wide consumption.

Usage:
    python tools/corridor/librosa_seed.py [input.wav] [/sdcard/Q/voice/fourier-seed.json]
"""
import json
import math
import os
import sys
import time
import wave

def clamp(v, lo=0.0, hi=1.0):
    return max(lo, min(hi, float(v)))

def extract_with_librosa(wav_path):
    import librosa
    import numpy as np
    y, sr = librosa.load(wav_path, sr=16000, mono=True, duration=10.0)
    if len(y) == 0:
        return None
    y_harm, y_perc = librosa.effects.hpss(y)
    harm_e = float(np.mean(y_harm ** 2))
    total_e = float(np.mean(y ** 2)) + 1e-12
    centroid = float(np.mean(librosa.feature.spectral_centroid(y=y, sr=sr))) / (sr * 0.5)
    flatness = float(np.mean(librosa.feature.spectral_flatness(y=y)))
    onset = float(np.mean(librosa.onset.onset_strength(y=y, sr=sr)))
    rms = clamp(math.sqrt(total_e) * 4.0)
    bloom6 = 1.0 - (1.0 - rms) ** 6
    fft_vals = np.fft.rfft(y[:2048] if len(y) >= 2048 else y)
    peak_idx = int(np.argmax(np.abs(fft_vals)))
    phase = float(np.angle(fft_vals[peak_idx])) if len(fft_vals) else 0.0
    return {
        "engine": "librosa",
        "ts": int(time.time()),
        "energy": round(rms, 5),
        "bloom6": round(bloom6, 5),
        "centroid": round(clamp(centroid), 5),
        "flux": round(clamp(onset * 0.25), 5),
        "harmonic": round(clamp(harm_e / total_e if harm_e > 0 else 1.0 - flatness), 5),
        "phase": round(phase % (2.0 * math.pi), 5),
    }

def extract_fallback(wav_path=None):
    samples = []
    if wav_path and os.path.isfile(wav_path):
        with wave.open(wav_path, "rb") as wf:
            raw = wf.readframes(min(4096, wf.getnframes()))
            sw = wf.getsampwidth()
            if sw == 2:
                import struct
                cnt = len(raw) // 2
                ints = struct.unpack("<" + "h" * cnt, raw[: cnt * 2])
                samples = [s / 32768.0 for s in ints]
    if not samples:
        # Clean synthetic harmonic chord seed when run without an input wav
        samples = [0.35 * math.sin(2 * math.pi * 7 * k / 256) + 0.15 * math.sin(2 * math.pi * 14 * k / 256) for k in range(256)]
    n = min(256, len(samples))
    total_e = sum(s * s for s in samples[:n]) / max(1, n)
    rms = clamp(math.sqrt(total_e) * 2.5)
    bloom6 = 1.0 - (1.0 - rms) ** 6
    mags = []
    phases = []
    for k in range(n // 2):
        re = sum(samples[t] * math.cos(-2 * math.pi * k * t / n) for t in range(n))
        im = sum(samples[t] * math.sin(-2 * math.pi * k * t / n) for t in range(n))
        mags.append(math.hypot(re, im))
        phases.append(math.atan2(im, re))
    tot_m = sum(mags) + 1e-12
    centroid = sum(i * m for i, m in enumerate(mags)) / (tot_m * max(1, len(mags) - 1))
    peak = max(range(len(mags)), key=lambda i: mags[i])
    return {
        "engine": "stdlib-dft",
        "ts": int(time.time()),
        "energy": round(rms, 5),
        "bloom6": round(bloom6, 5),
        "centroid": round(clamp(centroid), 5),
        "flux": round(clamp(rms * 0.4), 5),
        "harmonic": round(clamp(mags[peak] / (tot_m / len(mags) * 4.0)), 5),
        "phase": round(phases[peak] % (2.0 * math.pi), 5),
    }

def main():
    wav_path = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] != "-" else None
    out_path = sys.argv[2] if len(sys.argv) > 2 else os.path.join("D:\\Q" if os.name == "nt" else "/sdcard/Q", "voice", "fourier-seed.json")
    seed = None
    if wav_path and os.path.isfile(wav_path):
        try:
            seed = extract_with_librosa(wav_path)
        except Exception:
            seed = None
    if seed is None:
        seed = extract_fallback(wav_path)
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(seed, f, indent=2)
        f.write("\n")
    print(json.dumps(seed))

if __name__ == "__main__":
    main()
