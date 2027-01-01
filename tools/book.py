#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""The book of UniOS: everything that was said, everything that happened and every source file, one line each, in one file. The system is made from it.

    python3 tools/book.py missing PROMPTS.md <saved chat page.json>... [--since 2027-01-01]
        Which messages of masih in the chat the log lacks. First before every renewal: the log is the book's only source of what was said.
    python3 tools/book.py add <book> [--words PROMPTS.md] [--state CHECKLIST.md] [--device <folder Q/book>] [--repo <name>=<folder>[@<ref>]]... [--leave <repo>/<glob>=<why>]...
        Writes what the book does not hold yet at its end. What is there already is never changed or removed: a later line with the same id counts.
        Repositories: KoReader, IntellijCommunityAndroid, unios-apps.
    python3 tools/book.py make <book> <out> [--koreader <git folder of KOReader>]
        The system from the book alone: every source file of every repository, byte for byte, each compared with its checksum.
        UniOS's KoReader stands on the public KOReader of one commit; with --koreader that is laid under it.
    python3 tools/book.py same <made folder of a repository> <git folder>[@<ref>]
        Is what was made the same as the repository? Names what is not.
    python3 tools/book.py pages <book> <out folder or .zip>
        The book to read: book.md, one page for each day, one chapter for each part (apps/kos/docs.lua shows them).
    python3 tools/book.py --cases     the book function's own cases

The book holds private source and masih's own words: it goes to masih and never into this public repository. In words: functions/book.function.
"""
import argparse
import base64
import fnmatch
import hashlib
import io
import json
import re
import subprocess
import sys
import tarfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

import docs

BASE = {"KoReader": ("https://github.com/koreader/koreader", "739291bfbb52b23e430cf1ff92b3a0e2e16d3e6a")}
HEAD = "---record\ntype: book\n---\n"
PRODUCT = re.compile(r"^[^/]+/(build|\.gradle)/|^koreader/manual/")  # made by a build, not written by anybody
KEY_FILE = re.compile(r"\.(jks|keystore|p12|pk8|pem)$")
KEY = re.compile(r"\bAQ\.[0-9A-Za-z_-]{40}|AIza[0-9A-Za-z_-]{35}|gh[pousr]_[0-9A-Za-z]{36}|github_pat_[0-9A-Za-z_]{40}|\bhf_[A-Za-z0-9]{34}|-----BEGIN [A-Z ]*PRIVATE KEY-----\s+[A-Za-z0-9+/]{40}")
ROME = timedelta(hours=1)  # winter; the log names the zone, and all its days so far are in winter
MONTHS = "January February March April May June July August September October November December".split()


def git(folder, *args, text=True):
    out = subprocess.run(["git", "-C", str(folder), *args], check=True, stdout=subprocess.PIPE).stdout
    return out.decode("utf-8", "replace") if text else out


# ---------------------------------------------------------------- the file

def read(path):
    """The lines of the book, oldest first."""
    if not path.is_file():
        return []
    head, _, body = path.read_text("utf-8").partition("\n---\n")
    if not head.startswith("---record\ntype: book"):
        raise SystemExit(f"{path} is not a book")
    return [json.loads(x) for x in body.split("\n") if x]


def newest(lines):
    """{ id: its last line }, in the order in which the ids came first."""
    out = {}
    for x in lines:
        out[x["id"]] = x
    return out


def additions(lines, found):
    """Those of found that say something the book does not say yet, numbered on."""
    have, phi, out = newest(lines), lines[-1]["phi"] if lines else 0, []
    for x in found:
        if {k: v for k, v in have.get(x["id"], {}).items() if k != "phi"} != x:
            phi += 1
            have[x["id"]] = {"phi": phi, **x}
            out.append(have[x["id"]])
    return out


# ---------------------------------------------------------------- what was said, and how things stand

def when(text, before):
    """The moment a text names, in UTC; a day alone or nothing keeps what came before. Times without a zone are in Rome."""
    day = re.search(r"(20\d\d)-(\d\d)-(\d\d)", text)
    named = re.search(r"(\d{1,2}) (" + "|".join(MONTHS) + r")\b", text)
    hour = re.search(r"\b(\d\d):(\d\d)\b", text)
    date = day and (int(day[1]), int(day[2]), int(day[3])) or named and (2026, MONTHS.index(named[2]) + 1, int(named[1])) or None
    zone = timedelta(0) if "UTC" in text else ROME
    if not hour:
        return datetime(*date) if date and (before is None or datetime(*date).date() != before.date()) else before
    local = datetime(*(date or ((before + zone).timetuple()[:3] if before else (2026, 12, 9))), int(hour[1]), int(hour[2]))
    return local - zone


def stamp(t):
    return t.strftime("%Y-%m-%dT%H:%MZ")


def said(text):
    """masih's words out of docs/PROMPTS.md: one line for each ### there."""
    out, now, count = [], None, {}
    for block in re.split(r"^(?=##+ )", text, flags=re.M):
        title, _, body = block.partition("\n")
        if re.match(r"## \d+ [A-Z]", title):
            now = when(title, now)
        if not title.startswith("### "):
            continue
        title = title[4:].strip()
        result = re.search(r"^\*\*Result.*", body, re.M | re.S)
        words = (body[:result.start()] if result else body).strip()
        dated = re.search(r"\d\d:\d\d", title)
        now = when(title if dated else next((x for x in words.split("\n") if x.strip()), ""), now)
        title = re.sub(r"^20\d\d-\d\d-\d\d[^,]*, ", "", re.sub(r"^\d+\. ", "", title))
        name = f"said/{stamp(now)}/{title}"
        count[name] = count.get(name, 0) + 1
        out.append({"id": name + (f"/{count[name]}" if count[name] > 1 else ""), "did": "said", "at": stamp(now), "by": "masih", "title": title, "words": words,
                    "result": result[0].strip() if result else ""})
    return out


def missing(log, messages):
    """The person's messages whose beginning the log doesn't hold. One that holds a key is never shown."""
    plain = lambda s: re.sub(r"\W+", "", s)
    have, out = plain(log), {}
    for m in messages:
        if m["author"] == "user" and plain(m["body"])[:60] not in have and not KEY.search(m["body"]):
            out[m["id"]] = {"at": m["created_at"][:16] + "Z", "words": m["body"]}
    return sorted(out.values(), key=lambda x: x["at"])


def stands(text):
    """docs/CHECKLIST.md: one line for each point, with the heading it is under."""
    out, heading = [], ""
    for line in text.split("\n"):
        if line.startswith("## "):
            heading = line[3:].strip()
        elif m := re.match(r"- \[(.)\] (.+)", line):
            out.append({"id": f"state/{heading}/{m[2][:70]}", "did": "state", "under": heading, "done": {"x": True, "~": "partly"}.get(m[1], False), "text": m[2]})
        elif out and line.startswith("  ") and out[-1]["under"] == heading and line.strip():
            out[-1]["text"] += "\n" + line.strip()
    return out


def from_devices(folder):
    """What masih told the book on a device, and what happened there: apps/kos/book.lua writes these lines itself."""
    out = []
    for f in sorted(folder.glob("*.record")):
        for y in f.read_text("utf-8").partition("\n---\n")[2].split("\n"):
            try:
                x = json.loads(y)
            except ValueError:  # a power cut left it unfinished
                continue
            if x.get("did") == "said":
                out.append({k: x[k] for k in ("id", "did", "at", "by", "title", "words", "result")})
    return out


# ---------------------------------------------------------------- what happened, and the source

def changes(name, folder, ref):
    """One line for each commit of ours, the oldest first."""
    span = f"{BASE[name][1]}..{ref}" if name in BASE else ref
    out = []
    for block in git(folder, "log", "--reverse", "--no-merges", "--no-renames", "--name-only", "--format=%x1e%H%x1f%an%x1f%ct%x1f%s%x1f%b%x1f", span).split("\x1e")[1:]:
        commit, by, at, title, why, files = block.split("\x1f")
        why = re.sub(r"^(Co-Authored-By|Claude-Session|Signed-off-by): .*\n?", "", why, flags=re.M | re.I).replace("[skip ci]", "").strip()
        out.append({"id": f"changed/{name}/{commit[:12]}", "did": "changed", "at": stamp(datetime.fromtimestamp(int(at), timezone.utc)), "by": "Claude" if by == "Claude" else "masih",
                    "repo": name, "title": title.replace("[skip ci]", "").strip(), "why": why, "files": files.split()})
    return out


def sources(name, folder, ref, leave):
    """One line for each source file; for KoReader only what differs from the public KOReader it stands on."""
    out, listed = [], {}
    for row in git(folder, "ls-tree", "-r", "-z", "--full-tree", ref).split("\0")[:-1]:
        (mode, kind, sha), path = row.split("\t")[0].split(), row.split("\t", 1)[1]
        listed[path] = (mode, kind, sha)
    if name in BASE:
        out.append({"id": f"base/{name}", "did": "base", "repo": name, "from": BASE[name][0], "commit": BASE[name][1]})
        rows = git(folder, "diff", "--no-renames", "--name-status", "-z", BASE[name][1], ref).split("\0")[:-1]
        status = dict(zip(rows[1::2], rows[0::2]))
        out += [{"id": f"file/{name}/{p}", "did": "gone", "repo": name, "path": p} for p, s in status.items() if s == "D"]
        listed = {p: x for p, x in listed.items() if p in status}
    data = contents(folder, [x[2] for x in listed.values() if x[1] == "blob"])
    for path, (mode, kind, sha) in listed.items():
        x = {"id": f"file/{name}/{path}", "did": "file", "repo": name, "path": path}
        if kind == "commit":
            out.append({**x, "did": "needs", "commit": sha})
            continue
        b = data[sha]
        why = next((w for glob, w in leave.items() if fnmatch.fnmatch(f"{name}/{path}", glob)), None) or (
            PRODUCT.search(path) and "made by a build" or KEY_FILE.search(path) and "a key")
        try:
            text = None if b"\0" in b else b.decode("utf-8")
        except UnicodeDecodeError:
            text = None
        if not why and text and KEY.search(text):
            why = "holds a key"
        x["sha256"] = hashlib.sha256(b).hexdigest()
        if why:
            out.append({**x, "did": "leftOut", "why": why, "size": len(b)})
        else:
            out.append({**x, **({} if mode == "100644" else {"mode": mode}), **({"text": text} if text is not None else {"base64": base64.b64encode(b).decode()})})
    return out


def contents(folder, shas):
    """{ sha: bytes }"""
    shas, out, at = sorted(set(shas)), {}, 0
    data = subprocess.run(["git", "-C", str(folder), "cat-file", "--batch"], input="\n".join(shas).encode() + b"\n", check=True, stdout=subprocess.PIPE).stdout
    for sha in shas:
        end = data.index(b"\n", at)
        size = int(data[at:end].split()[2])
        out[sha] = data[end + 1:end + 1 + size]
        at = end + size + 2
    return out


def vanished(lines, found, names):
    """Files the book has and the repositories have no longer."""
    here = {x["id"] for x in found}
    return [{"id": x["id"], "did": "gone", "repo": x["repo"], "path": x["path"]} for x in newest(lines).values()
            if x["id"].startswith("file/") and x["did"] != "gone" and x["repo"] in names and x["id"] not in here]


# ---------------------------------------------------------------- the system from the book

def inside(folder, path):
    """path in folder; a path that would lead out of it ends the work."""
    full = folder / path
    if Path(path).is_absolute() or ".." in Path(path).parts or not full.parent.resolve().is_relative_to(folder.resolve()):
        raise SystemExit(f"a path that leads out of its folder: {path}")
    return full


def make(lines, out, koreader=None):
    """Writes every repository into out; returns { repo: (files written, left out) }."""
    if out.exists() and any(out.iterdir()):
        raise SystemExit(f"{out} is not empty")
    done, last = {}, newest(lines).values()
    for x in last:
        if x["did"] == "base" and koreader:
            (out / x["repo"]).mkdir(parents=True)
            with tarfile.open(fileobj=io.BytesIO(git(koreader, "archive", x["commit"], text=False))) as t:
                t.extractall(out / x["repo"], filter="tar")
    for x in last:
        if x["id"].startswith("file/"):
            written, left = done.setdefault(x["repo"], ([], []))
            f = inside(out / x["repo"], x["path"])
            if x["did"] == "file":
                b = x["text"].encode() if "text" in x else base64.b64decode(x["base64"])
                if hashlib.sha256(b).hexdigest() != x["sha256"]:
                    raise SystemExit(f"damaged: {x['path']}")
                f.parent.mkdir(parents=True, exist_ok=True)
                f.unlink(missing_ok=True)
                if x.get("mode") == "120000":
                    f.symlink_to(b.decode())
                else:
                    f.write_bytes(b)
                    f.chmod(0o755 if x.get("mode") == "100755" else 0o644)
                written.append(x["path"])
            elif x["did"] == "gone":
                f.unlink(missing_ok=True)
            else:
                left.append(x["path"])
    return done


def same(made, folder, ref):
    """What is not the same: [(path, what)]"""
    wrong, listed = [], set()
    for row in git(folder, "ls-tree", "-r", "-z", "--full-tree", ref).split("\0")[:-1]:
        (mode, kind, sha), path = row.split("\t")[0].split(), row.split("\t", 1)[1]
        listed.add(path)
        f = made / path
        if kind == "commit":
            continue
        if not f.is_file() and not f.is_symlink():
            wrong.append((path, "missing"))
            continue
        b = str(f.readlink()).encode() if f.is_symlink() else f.read_bytes()
        if hashlib.sha1(b"blob %d\0" % len(b) + b).hexdigest() != sha:
            wrong.append((path, "different"))
        elif mode != ("120000" if f.is_symlink() else "100755" if f.stat().st_mode & 0o100 else "100644"):
            wrong.append((path, "its right to run"))
    wrong += [(p, "too many") for p in sorted(x.relative_to(made).as_posix() for x in made.rglob("*") if x.is_file() or x.is_symlink()) if p not in listed]
    return wrong


# ---------------------------------------------------------------- the pages

MARK = {True: "✓", "partly": "◐", False: "○"}


def clock(at, form="%H:%M"):
    return (datetime.strptime(at, "%Y-%m-%dT%H:%MZ") + ROME).strftime(form)


def quoted(text):
    return "\n".join(x if x.startswith(">") or not x else "> " + x for x in text.split("\n"))


def lower(text, by=3):
    """Headings inside a text may not be those of the page."""
    return re.sub(r"^(#+) ", lambda m: "#" * min(6, len(m[1]) + by) + " ", text, flags=re.M)


def local(text):
    """Links that lead out of the book to files of the docs folder become plain words."""
    return re.sub(r"\[([^\]]+)\]\((?!https?:|app:|book)[^)]*\)", r"\1", text)


def parts_of(last):
    """{ name: { title, about, code } } out of the functions in the book"""
    out = {}
    for x in last.values():
        m = re.fullmatch(r"functions/(\w+)\.function/\1\.description", x.get("path", ""))
        if m and x["did"] == "file":
            p = out.setdefault(m[1], {"title": docs.words(m[1]), "about": x["text"].split("\n")[0], "code": []})
            p["code"] += [c for c in docs.code_paths(x["text"]) if c not in p["code"]]
    return out


def names(text, parts):
    """The parts a text names: as code, or a name that is no ordinary word."""
    found = set(re.findall(r"`([a-z]\w*)`", text)) | set(re.findall(r"\b[a-z]+[A-Z]\w*\b", text))
    return [n for n in sorted(found) if n in parts]


def told(x):
    return f"**{clock(x['at'])} · مسیح** · {x['title']}\n\n{quoted(lower(local(x['words'])))}\n" + (f"\n{lower(local(x['result']))}\n" if x["result"] else "")


def happened(x, links=""):
    return f"**{clock(x['at'])}** · {x['title']}" + (f" · {links}" if links else "") + "\n" + (f"\n{lower(x['why'])}\n" if x["why"] else "")


def pages(lines):
    """{ name: text }"""
    last = newest(lines)
    parts = parts_of(last)
    words = sorted((x for x in last.values() if x["did"] == "said"), key=lambda x: x["at"])
    events = sorted((x for x in last.values() if x["did"] == "changed" and x["title"] != "Index"), key=lambda x: x["at"])
    state = [x for x in last.values() if x["did"] == "state"]
    files = [x for x in last.values() if x["did"] == "file"]
    owner = {}
    for n, p in parts.items():  # as in docs.py: a file belongs to the part that names it earliest and has the fewest others
        for i, c in enumerate(p["code"]):
            rank = (i, len(p["code"]), n)
            owner[c] = min(owner.get(c, rank), rank)
        owner[f"functions/{n}.function"] = (0, 0, n)
    of_event = {x["id"]: sorted({owner[k][2] for f in x["files"] for k in (f, "/".join(f.split("/")[:2])) if k in owner}) for x in events}
    of_words = {x["id"]: names(x["result"] + "\n" + x["words"], parts) for x in words}
    link = lambda ns: " · ".join(f"[{parts[n]['title']}](book-{n}.md)" for n in ns[:6])
    out, days = {}, {}
    for x in words + events:
        days.setdefault(clock(x["at"], "%Y-%m-%d"), []).append(x)
    order = sorted(days)
    for i, d in enumerate(order):
        text = [f"# {d}\n", " · ".join(["[کتاب](book.md)"] + [f"[{order[k]}](book-{order[k]}.md)" for k in (i - 1, i + 1) if 0 <= k < len(order)]) + "\n"]
        for x in sorted(days[d], key=lambda x: x["at"]):
            text.append(told(x) + (f"\n{link(of_words[x['id']])}\n" if of_words[x["id"]] else "") if x["did"] == "said" else happened(x, link(of_event[x["id"]])))
        out[f"book-{d}.md"] = "\n".join(text)
    for n, p in parts.items():
        text = [f"# {p['title']}\n", f"> {p['about']}\n", f"[سورس کد کامل و قانون‌های این بخش]({n}.md)\n\n[کتاب](book.md)\n"]
        said_here = [x for x in words if n in of_words[x["id"]]]
        states = [x for x in state if n in names(x["text"] + "\n" + x["under"], parts)]
        event_here = [x for x in events if n in of_event[x["id"]]]
        if said_here:
            text += ["## حرف‌های مسیح\n"] + [f"[{clock(x['at'], '%Y-%m-%d')}](book-{clock(x['at'], '%Y-%m-%d')}.md)\n\n" + told(x) for x in said_here]
        if states:
            text += ["## وضع کار\n"] + [f"- {MARK[x['done']]} " + " ".join(local(x["text"]).split("\n")) for x in states] + [""]
        if event_here:
            text += ["## اتفاق‌ها\n"] + [f"[{clock(x['at'], '%Y-%m-%d')}](book-{clock(x['at'], '%Y-%m-%d')}.md) " + happened(x) for x in event_here]
        out[f"book-{n}.md"] = "\n".join(text)
    size = sum(len(x.get("text", "").encode()) or len(x.get("base64", "")) * 3 // 4 for x in files)
    out["book.md"] = "\n".join([
        "# کتاب UniOS\n",
        "هر چه مسیح گفت، هر اتفاقی که افتاد و هر سورس کد، هر کدام یک خط، پشت سر هم. سیستم از روی همین خط‌ها ساخته می‌شود. چیزی پاک نمی‌شود؛ خط تازه به آخر کتاب اضافه می‌شود و آخرین خط حساب است.\n",
        f"| | |\n|---|---|\n| پیام‌های مسیح | {len(words)} |\n| اتفاق‌ها (commit) | {len(events)} |\n| فایل‌های سورس | {len(files)}، {size / 1e6:.1f} MB |\n| بخش‌ها | {len(parts)} |\n| آخرین خط | {lines[-1]['phi']} |\n",
        "[این دستگاه](book-here.md): چه اتفاقی اینجا افتاده، و چه به کتاب گفته‌ای.\n",
        "## روزها\n"] + [f"- [{d}](book-{d}.md): {sum(x['did'] == 'said' for x in days[d])} پیام، {sum(x['did'] == 'changed' for x in days[d])} اتفاق" for d in reversed(order)] + [
        "\n## فصل‌ها\n"] + [f"- [{p['title']}](book-{n}.md): {p['about'][:160]}" for n, p in sorted(parts.items())] + [
        "\n## از کتاب تا سیستم\n",
        "کل کتاب یک فایل است: `UniOS.record`. این دستور همهٔ سورس کد را فقط از روی آن می‌سازد و هر فایل را با checksum خودش می‌سنجد:\n",
        "```bash\npython3 tools/book.py make UniOS.record system --koreader koreader\n```\n",
        "چیزهایی که در کتاب نیست: کلیدها، محصول‌های build، و فایل‌های بزرگی که هیچ‌وقت در سورس نبوده‌اند (مدل‌های زبان، Linux، IntelliJ)."])
    out["book-here.md"] = "# این دستگاه\n\nاین صفحه وقتی نوشته می‌شود که [کتاب](app:book) باز شود.\n"
    return {n: (t.rstrip("\n") + "\n" + docs.FOOT).encode() for n, t in out.items()}


# ---------------------------------------------------------------- cases and orders

def cases():
    folder = docs.ROOT / "functions/book.function"
    asked, answered = ((folder / f"book.{p}").read_text("utf-8").split("\n")[:-1] for p in ("input", "output"))
    do = {"additions": additions, "said": said, "stands": stands, "missing": missing, "newest": lambda lines: list(newest(lines).values()),
          "names": lambda text, parts: names(text, parts), "product": lambda p: bool(PRODUCT.search(p)), "key": lambda p: bool(KEY_FILE.search(p))}
    for q, a in zip(asked, answered, strict=True):
        what, *given = json.loads(q)
        got = do[what](*given)
        assert got == json.loads(a), f"{q}\n got {json.dumps(got, ensure_ascii=False)}\nwant {a}"
    print(f"{len(asked)} cases, all right")


def place(text):
    folder, _, ref = text.partition("@")
    return Path(folder), ref or "HEAD"


def main():
    if sys.argv[1:] == ["--cases"]:
        return cases()
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="do", required=True)
    c = sub.add_parser("missing")
    c.add_argument("words", type=Path)
    c.add_argument("chat", type=Path, nargs="+")
    c.add_argument("--since", default="")
    a = sub.add_parser("add")
    a.add_argument("book", type=Path)
    a.add_argument("--words", type=Path)
    a.add_argument("--state", type=Path)
    a.add_argument("--device", type=Path)
    a.add_argument("--repo", action="append", default=[])
    a.add_argument("--leave", action="append", default=[])
    m = sub.add_parser("make")
    m.add_argument("book", type=Path)
    m.add_argument("out", type=Path)
    m.add_argument("--koreader", type=Path)
    s = sub.add_parser("same")
    s.add_argument("made", type=Path)
    s.add_argument("git")
    g = sub.add_parser("pages")
    g.add_argument("book", type=Path)
    g.add_argument("out", type=Path)
    a = p.parse_args()
    if a.do == "missing":
        chat = [m for f in a.chat for m in json.loads(f.read_text("utf-8"))["messages"] if m["created_at"] >= a.since]
        for x in missing(a.words.read_text("utf-8"), chat):
            print(f"## {x['at']}\n{x['words']}\n")
    elif a.do == "add":
        lines, found, code = read(a.book), [], []
        found += said(a.words.read_text("utf-8")) if a.words else []
        found += from_devices(a.device) if a.device else []
        leave = dict(x.split("=", 1) for x in a.leave)
        for r in a.repo:
            name, _, where = r.partition("=")
            found += changes(name, *place(where))
            code += sources(name, *place(where), leave)
        found.sort(key=lambda x: x["at"])
        found += stands(a.state.read_text("utf-8")) if a.state else []
        new = additions(lines, found + code + vanished(lines, code, {r.partition("=")[0] for r in a.repo}))
        if new:
            with a.book.open("a", encoding="utf-8", newline="\n") as f:
                f.write(("" if lines else HEAD) + "".join(json.dumps(x, ensure_ascii=False) + "\n" for x in new))
        count = {}
        for x in new:
            count[x["did"]] = count.get(x["did"], 0) + 1
        print(f"{a.book}: {len(new)} new lines {count}, {a.book.stat().st_size} bytes")
    elif a.do == "make":
        for repo, (written, left) in make(read(a.book), a.out, a.koreader).items():
            print(f"{repo}: {len(written)} files, {len(left)} not in the book")
    elif a.do == "same":
        folder, ref = place(a.git)
        wrong = same(a.made, folder, ref)
        print("\n".join(f"{what}\t{path}" for path, what in wrong) or "all the same")
    else:
        docs.write(a.out, pages(read(a.book)))


if __name__ == "__main__":
    main()
