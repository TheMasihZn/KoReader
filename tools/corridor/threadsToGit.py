#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Threads of thought → a real git history, so IntelliJ's Git log shows them.

Masih (2026-12-19): use the same UI git uses to show what happened to a
repository (what merged with what, why it was forked) to show the processes of
thought and of the LLM, and the .record footprint they left: in what order it is
saved, thought and done.

Every step becomes a commit on its thread's branch, one thought = one file (its
name is the command's title, its content the chat or record that made it); a
branch starts from its origin's latest commit; a merge is a merge commit back into
the origin. Open the result in IntelliJ (Git → Log) or `git log --graph --all`.

    python3 threadsToGit.py Q/threads/session.threads.jsonl Q/thoughts.git
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path


def git(repo: Path, *args: str, env: dict | None = None) -> str:
    return subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True, text=True,
                          env={**os.environ, **(env or {})}).stdout.strip()


def camel(title: str) -> str:
    words = re.findall(r"[0-9A-Za-z\u0600-\u06FF]+", title or "thought")
    if not words:
        return "thought"
    return (words[0].lower() + "".join(w[:1].upper() + w[1:] for w in words[1:]))[:60]


def build(events: list[dict], repo: Path, author: str = "Masih (thoughts)") -> Path:
    repo.mkdir(parents=True, exist_ok=True)
    if not (repo / ".git").exists():
        git(repo, "init", "-q", "-b", "main")
    env = {"GIT_AUTHOR_NAME": author, "GIT_AUTHOR_EMAIL": "thoughts@unios.local",
           "GIT_COMMITTER_NAME": author, "GIT_COMMITTER_EMAIL": "thoughts@unios.local"}
    git(repo, "commit", "-q", "--allow-empty", "-m", "the initial state", env=env)
    counter = 0
    for e in events:
        kind, thread = e.get("kind"), e.get("thread")
        if kind == "branch":
            git(repo, "checkout", "-q", e["parent"])
            git(repo, "checkout", "-q", "-b", thread)
        elif kind == "step":
            git(repo, "checkout", "-q", thread)
            counter += 1
            name = f"{counter}.{camel(e.get('title', ''))}.thought"
            (repo / name).write_text(e.get("content") or e.get("title") or "", encoding="utf-8")
            git(repo, "add", name)
            git(repo, "commit", "-q", "-m", e.get("title") or name, env=env)
        elif kind == "merge":
            git(repo, "checkout", "-q", e["parent"])
            message = f"{thread} merges back into {e['parent']}" + (f": {e['title']}" if e.get("title") else "")
            git(repo, "merge", "-q", "--no-ff", thread, "-m", message, env=env)
    git(repo, "checkout", "-q", "main")
    return repo


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    events = [json.loads(line) for line in Path(sys.argv[1]).read_text(encoding="utf-8").splitlines() if line.strip()]
    print(build(events, Path(sys.argv[2])))


if __name__ == "__main__":
    main()
