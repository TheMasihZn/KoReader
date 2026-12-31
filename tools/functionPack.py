#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Checks and packs the functions in functions/ (format: functions/saveFunction.function).

    python3 tools/functionPack.py                 check all of them
    python3 tools/functionPack.py out/ [name...]  check, then write into out/ for Q/functions:
        <name>.function.zip   the parts and the code (Chat to app reads this)
        <name>.function       the same parts as one text, for a model that cannot open a zip
    python3 tools/functionPack.py --cases         saveFunction's own cases
"""
import json
import re
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CREDIT = dict(line.split("\t", 1) for line in (ROOT / "frontend/apps/kos/credit.tsv").read_text(encoding="utf-8").splitlines())
PARTS = ["description", "functionality", "input", "output"]
FIELDS = ["Kind", "Check"]
HEADINGS = ["Input Contract", "Output Contract", "Execution Behavior", "Rules", "Translate"]


def code_paths(description):
    line = re.search(r"^- Code: (.+)$", description, re.M)
    return [p.strip() for p in line[1].split(",")] if line else []


def problems(name, files):
    """files: { file name: text }. Returns what is wrong, in reading order."""
    out = []
    if not re.fullmatch(r"[a-z][A-Za-z0-9]*", name):
        out.append("name: camelCase, first letter lowercase")
    text = {}
    for part in PARTS:
        text[part] = files.get(f"{name}.{part}", "")
        if not text[part].strip():
            out.append(f"{name}.{part} is missing or empty")
    description = text["description"]
    if description.strip():
        if not 0 < len(description.split("\n")[0]) <= 160:
            out.append("description: the first line says what it does, in at most 160 characters")
        if not re.search(r"^Why: \S", description, re.M):
            out.append("description: no Why")
        for field in FIELDS:
            if not re.search(rf"^- {field}: \S", description, re.M):
                out.append(f"description: no {field}")
        if "- Kind: code" in description and not code_paths(description):
            out.append("description: no Code")
    if text["functionality"].strip():
        for heading in HEADINGS:
            if not re.search(rf"^## {heading}$", text["functionality"], re.M):
                out.append(f"functionality: no '## {heading}'")
    asked, answered = (len(text[p].splitlines()) for p in ("input", "output"))
    if asked and answered and asked != answered:
        out.append(f"{asked} input lines but {answered} output lines")
    return out


def load(folder):
    return {p.name: p.read_text(encoding="utf-8") for p in sorted(folder.iterdir()) if p.is_file()}


def pack(name, files, out):
    commit = subprocess.run(["git", "log", "-1", "--format=%h %cI"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
    files = {f"{name}.{part}": files[f"{name}.{part}"] for part in PARTS}
    files[f"{name}.description"] = files[f"{name}.description"].rstrip("\n") + f"\n- Packed from: KoReader {commit}\n- UniOS, by {CREDIT['name']} ({CREDIT['nameFa']}), {CREDIT['role']}\n"
    whole = "\n".join(f"=== {file} ===\n{text}" for file, text in files.items())
    (out / f"{name}.function").write_text(whole, encoding="utf-8")
    with zipfile.ZipFile(out / f"{name}.function.zip", "w", zipfile.ZIP_DEFLATED) as z:
        for file, text in files.items():
            z.writestr(file, text)
        for path in code_paths(files[f"{name}.description"]):
            z.write(ROOT / path, f"code/{path}")


def main(args):
    if args == ["--cases"]:
        base = ROOT / "functions/saveFunction.function/saveFunction"
        asked, answered = (base.with_suffix(s).read_text(encoding="utf-8").splitlines() for s in (".input", ".output"))
        for i, (a, b) in enumerate(zip(asked, answered), 1):
            case = json.loads(a)
            got = problems(case["name"], case["files"])
            if got != json.loads(b):
                sys.exit(f"case {i}: expected {b}, got {json.dumps(got)}")
        print(f"saveFunction: {len(asked)} cases ok")
        return
    out, wanted = Path(args[0]) if args else None, set(args[1:])
    bad = False
    for folder in sorted((ROOT / "functions").glob("*.function")):
        name = folder.name.removesuffix(".function")
        if wanted and name not in wanted:
            continue
        files = load(folder)
        found = problems(name, files)
        found += [f"code not found: {p}" for p in code_paths(files.get(f"{name}.description", "")) if not (ROOT / p).is_file()]
        print(f"{name}: {'; '.join(found) or 'ok'}")
        bad = bad or bool(found)
        if out and not found:
            out.mkdir(parents=True, exist_ok=True)
            pack(name, files, out)
    sys.exit(bad)


if __name__ == "__main__":
    main(sys.argv[1:])
