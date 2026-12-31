#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""The training side of functions/commandModel.function: the prompt of generate.py for its cases.

    python3 tools/commandModel/test.py       (the other side: luajit tests/kos/commandmodeltest.lua)
"""
import json
from pathlib import Path

import generate

base = Path(__file__).resolve().parents[2] / "functions/commandModel.function"
asked = (base / "commandModel.input").read_text(encoding="utf-8").splitlines()
wanted = (base / "commandModel.output").read_text(encoding="utf-8").splitlines()
assert asked and len(asked) == len(wanted)
for case, want in zip(asked, wanted):
    case = json.loads(case)
    assert generate.prompt(case, case["say"]) == json.loads(want), case
print("prompt ok, %d cases" % len(asked))
