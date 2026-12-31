#!/usr/bin/env python3
"""Puts one line at the head of UniOS's own source files: who UniOS is by. The words come from frontend/apps/kos/credit.tsv.

    python3 tools/credit.py [--not-in <commit>] [<repository>] [--write]

Without --write it only counts. Run it once after the last merge before a base, not on a branch: it touches every file.
Files of others are left alone: all that <commit> (KOReader's own, here origin/master) has, all that names a licence or a copyright, and in
Kotlin and Java all whose package isn't ours. A file that has the line keeps it; changed words replace it.
"""
import argparse
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MARK = {"lua": "--", "kt": "//", "java": "//", "rs": "//", "py": "#", "sh": "#"}
OURS = re.compile(r"^package (zn\.masih|dev\.apkintellij|io\.github\.themasihzn|com\.theMasihZn)", re.M)
OTHERS = re.compile(r"copyright|SPDX-|licensed under|\bLICENSE\b", re.I)


def stamped(text, mark, line):
    shebang, rest = re.match(r"((?:#!.*\n)?)([\s\S]*)", text).groups()
    rest = re.sub(rf"\A{re.escape(mark)} UniOS, by .*\n", "", rest)
    return f"{shebang}{mark} {line}\n{rest}"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("repo", nargs="?", type=Path, default=ROOT)
    p.add_argument("--not-in")
    p.add_argument("--write", action="store_true")
    a = p.parse_args()
    git = lambda *args: subprocess.run(["git", *args], cwd=a.repo, capture_output=True, text=True, check=True).stdout.splitlines()
    c = dict(l.split("\t", 1) for l in (ROOT / "frontend/apps/kos/credit.tsv").read_text("utf-8").splitlines())
    line = f"UniOS, by {c['name']} ({c['nameFa']}), {c['role']}"
    theirs = set(git("ls-tree", "-r", "--name-only", a.not_in)) if a.not_in else set()
    count = 0
    for f in git("ls-files"):
        mark = MARK.get(f.rsplit(".", 1)[-1])
        path = a.repo / f
        if not mark or f in theirs or path.is_symlink():
            continue
        try:
            text = path.read_bytes().decode("utf-8")
        except UnicodeDecodeError:
            continue
        if OTHERS.search(text[:3000]) or mark == "//" and f.endswith((".kt", ".java")) and not OURS.search(text):
            continue
        new = stamped(text, mark, line)
        count += 1
        if a.write and new != text:
            path.write_bytes(new.encode("utf-8"))
    print(f"{count} files are UniOS's own" + ("" if a.write else "; --write puts the line in"))


if __name__ == "__main__":
    main()
