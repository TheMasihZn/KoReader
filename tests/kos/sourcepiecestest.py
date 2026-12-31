#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""tools/pieces.py with the cases of functions/sourcePieces.function and with this repository:  python3 tests/kos/sourcepiecestest.py"""
import json
import subprocess
import sys
sys.dont_write_bytecode = True
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import pieces as P

titles, patterns = P.table(P.TABLE.read_text("utf-8"))
F = ROOT / "functions/sourcePieces.function/sourcePieces"
n = bad = 0
for given, want in zip(F.with_suffix(".input").read_text().splitlines(), F.with_suffix(".output").read_text().splitlines(), strict=True):
    c = json.loads(given)
    got = P.piece(c, patterns) if isinstance(c, str) else {k: sorted(v) for k, v in P.needs(set(c["files"]), c["files"], c["base"], patterns).items()}
    n += 1
    if got != json.loads(want):
        bad += 1
        print("FAIL", given, got)
for wrong in ("a\tA\tx/\nb\tB\tx/", "a\tA\t\na\tA\t", "Big\tB\t"):
    n += 1
    try:
        P.table(wrong)
        bad += 1
        print("FAIL taken:", repr(wrong))
    except SystemExit:
        pass
n += 1
r = subprocess.run([sys.executable, ROOT / "tools/pieces.py", "check"], capture_output=True, text=True)
if r.returncode:
    bad += 1
    print("FAIL", r.stdout)
print(f"{n} checks, {bad} failures")
sys.exit(bool(bad))
