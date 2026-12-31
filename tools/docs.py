#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""The documentation of UniOS as .md pages: one page for each part, with the whole source code in it, so that another AI can build it again.

    python3 tools/docs.py <out> [--android <IntellijCommunityAndroid>] [--more <folder>]...
        <out> is a folder, or a file ending in .zip (what UniOS carries: frontend/apps/kos/docs.zip). --more: folders copied in as they are
        (chats, records); they are private, so they go into a module for masih and never into this repository.
    python3 tools/docs.py --cases     docPages' own cases

A page is made from functions/<name>.function (what it does, in words) and from the files on its line "Code". Plugins and files of
frontend/apps/kos that no function names get a page of their own: the comment at their head and the code.
Every page ends with who UniOS is by (frontend/apps/kos/credit.tsv) and leads to about.md, which lists the papers: papers/papers.tsv of the
Android repository, one line each: file, title, web address or DOI (empty until it is published; from then on the link goes there).
where.tsv says for each source file which page is its own; apps/kos/docs.lua reads it. In words: functions/docPages.function.
"""
import argparse
import json
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOST = 200_000  # bytes of one source file inside a page; a bigger one is data, and only named
LANG = {"lua": "lua", "kt": "kotlin", "kts": "kotlin", "java": "java", "py": "python", "rs": "rust", "js": "javascript", "css": "css", "html": "html", "sh": "bash",
        "json": "json", "xml": "xml", "csv": "csv", "tsv": "csv", "md": "markdown", "m": "matlab", "toml": "toml"}

# Programs whose work is done in the Android repository: the page about that.
ANDROID = {"djai": "separateSong", "gaze": "gazePoint", "models": "fetchModel", "lockscreen": "lockFace", "laptop": "laptopDoor", "sandbox": "androidSandbox",
           "connect": "commandOnPhone", "cluster": "cluster"}


CREDIT = dict(line.split("\t", 1) for line in (ROOT / "frontend/apps/kos/credit.tsv").read_text("utf-8").splitlines())
FOOT = "\n---\n\n[{nameFa}](about.md)، {roleFa}\n\n[{name}](about.md), {role}\n".format(**CREDIT)


def about_page(papers):
    """papers: the text of papers.tsv"""
    out = ["# UniOS\n", "**{nameFa}**، {roleFa}\n\n**{name}**, {role}\n".format(**CREDIT), "## Papers\n"]
    for line in papers.splitlines():
        file, title, url = (line.split("\t") + ["", ""])[:3]
        out.append(f"- [{title}]({url or 'papers/' + file}), {CREDIT['name']}" + ("" if url else " (draft, not published yet)"))
    if not papers.strip():
        out.append("The papers are not part of this copy.")
    return "\n".join(out + ["\n## Built on\n", "UniOS is built on KOReader and other free software. Their authors and licences stay named where their work is: "
                            "KOReader, Affero GPL v3, https://koreader.rocks\n\n[Start](UniOS.md)\n"])


def words(name):
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", " ", name).capitalize()


def code_paths(description):
    """The files on the line Code; "a/b/ (X.kt, Y.kt); in KoReader c.lua" means a/b/X.kt, a/b/Y.kt and c.lua."""
    line = re.search(r"^- Code: (.+)$", description, re.M)
    text = re.sub(r"([\w./-]+/) \(([^)]*)\)", lambda m: ", ".join(m[1] + p.strip() for p in m[2].split(",")), line[1] if line else "")
    return re.findall(r"[\w.-]+(?:/[\w.-]+)*\.\w+", text)


def fenced(text, lang=""):
    longest = max((len(m) for m in re.findall(r"`{3,}", text)), default=2)
    fence = "`" * (longest + 1)
    return f"{fence}{lang}\n{text.rstrip()}\n{fence}\n"


def head(text):
    """The comment a source file begins with, without the line that tools/credit.py puts above it."""
    text = re.sub(r"\A((?:#!.*\n)?)(?:--|//|#) UniOS, by .*\n", r"\1", text)
    m = re.match(r"\s*--\[(=*)\[-*\n?(.*?)\]\1\]", text, re.S) or re.match(r'\s*(?:#!.*\n)?("{3})(.*?)"{3}', text, re.S) or re.match(r"\s*(/)\*\*?(.*?)\*/", text, re.S)
    if m:
        return re.sub(r"^ \* ?", "", m[2], flags=re.M).strip()
    lines = re.match(r"(?:--[^\n]*\n)+", text)
    return re.sub(r"^-- ?", "", lines[0], flags=re.M).strip() if lines else ""


class Source:
    """A file by its name, in the first repository that has it."""

    def __init__(self, roots):
        self.roots = roots

    def find(self, path):
        return next((r / path for r in self.roots if (r / path).is_file()), None)

    def section(self, path):
        f = self.find(path)
        if not f:
            return f"### {path}\n\nNot in the repositories this page was made from.\n"
        data = f.read_bytes()
        if b"\0" in data or len(data) > MOST:
            return f"### {path}\n\nData, {len(data)} bytes: take the file itself.\n"
        text = data.decode("utf-8", "replace").replace("\r\n", "\n")
        return f"### {path}\n\n{fenced(text, LANG.get(f.suffix[1:], ''))}"


AGAIN = ("Give this whole page to an AI and write: *Build this part again in {how}. Keep every rule under \"How it works\"; "
         "the examples have to come out the same.* The source code below is complete as far as this part goes.\n")


def page(title, about, facts, body, cases, paths, source):
    out = [f"# {title}\n", f"> {about}\n" if about else ""]
    out += [facts.strip() + "\n"] if facts.strip() else []
    out += ["## Build it again\n", AGAIN.format(how="the language and for the system I name")]
    out += ["## How it works\n", body.strip() + "\n"] if body.strip() else []
    if cases:
        out += ["## Examples\n", "Each line that goes in, and under it what has to come out.\n", fenced("\n".join(f"in   {a}\nout  {b}" for a, b in cases))]
    out += ["## Source code\n"] + [source.section(p) for p in paths]
    return "\n".join(x for x in out if x)


def function_page(name, files, source, known=(), also=()):
    description, functionality = files[f"{name}.description"], files.get(f"{name}.functionality", "")
    first, _, rest = description.partition("\n")
    rest = re.sub(r"^- (Kind|Code): .*\n?", "", rest, flags=re.M)
    rest = re.sub(r"\b([a-z]\w+)\.function\b", lambda m: f"[{m[1]}]({m[1]}.md)" if m[1] in known else m[0], rest)
    body = re.sub(r"\A\s*# .*\n", "", functionality)
    body = re.sub(r"^(#+) ", r"#\1 ", body, flags=re.M)
    lines = [files.get(f"{name}.{p}", "").splitlines() for p in ("input", "output")]
    paths = list(dict.fromkeys([*code_paths(description), *also]))
    return page(words(name), first, rest, body, list(zip(*lines))[:200], paths, source), paths


def own_page(title, about, paths, source):
    f = source.find(paths[0])
    return page(title, about, "", head(f.read_text("utf-8", "replace")) if f else "", [], paths, source)


def field(text, name):
    m = re.search(name + r'\s*=\s*_?\(?(?:\[\[(.*?)\]\]|"((?:[^"\\]|\\.)*)")', text, re.S)
    return " ".join((m[1] or m[2]).split()) if m else ""


RECORDS = """# Records

A record is a file with a short head (`---record`, then `key: value`) and one line for each thing that happened.

| File | What it holds |
|---|---|
| `records/parts.record` | Every page of these docs with the files it is made of |
| `records/chats/*.record` | Every line of every chat: who, when, what. Only in masih's own copy |
| `Q/masterRecord/*.record` | Every file that a program made, changed, moved or deleted on this device: [Master record](../masterRecord.md) |

UniOS writes the last one by itself, so it is always up to date.
"""


def build(roots, more):
    """{ path in the folder: bytes }"""
    source, pages, groups, owner = Source(roots), {}, [], {}
    functions, also = {}, {}
    for root in roots:
        for folder in sorted((root / "functions").glob("*.function")):
            files = {p.name: p.read_text("utf-8") for p in folder.iterdir() if p.is_file()}
            first = functions.setdefault(folder.stem, files)
            if first is not files: # the same function in the other system: its files too
                also[folder.stem] = code_paths(files[f"{folder.stem}.description"])
    done, group = set(), []
    for name, files in sorted(functions.items()):
        text, paths = function_page(name, files, source, functions, also.get(name, []))
        pages[f"{name}.md"] = text
        group.append((name, words(name), files[f"{name}.description"].split("\n")[0]))
        for i, p in enumerate(paths): # its page is the one that names it earliest and has the fewest other files
            rank = (i, len(paths), name)
            owner[p] = min(owner.get(p, rank), rank)
        done.update(paths)
    groups.append(("Parts, described in words", group))
    group, plugins = [], ROOT / "plugins"
    for folder in sorted(plugins.glob("*.koplugin")):
        rel = folder.relative_to(ROOT).as_posix()
        if f"{rel}/main.lua" in done or not (folder / "main.lua").is_file():
            continue
        meta = (folder / "_meta.lua").read_text("utf-8") if (folder / "_meta.lua").is_file() else ""
        name = "program-" + folder.stem
        paths = [f"{rel}/main.lua"] + sorted(p.relative_to(ROOT).as_posix() for p in folder.rglob("*.lua") if p.name != "main.lua")
        title, about = field(meta, "fullname") or folder.stem, field(meta, "description")
        pages[f"{name}.md"] = own_page(title, about, paths, source)
        group.append((name, title, about))
        for p in paths:
            owner.setdefault(p, (0, 0, name))
    groups.append(("Programs", group))
    group = []
    for f in sorted((ROOT / "frontend/apps/kos").rglob("*.lua")):
        rel = f.relative_to(ROOT).as_posix()
        if rel in owner or f.name == "buildcommits.lua":
            continue
        name = "file-" + f.relative_to(ROOT / "frontend/apps/kos").with_suffix("").as_posix().replace("/", "-")
        about = head(f.read_text("utf-8")).split("\n\n")[0].replace("\n", " ")
        pages[f"{name}.md"] = own_page(f.name, "", [rel], source)
        group.append((name, f.name, about))
        owner[rel] = (0, 0, name)
    groups.append(("Other files of UniOS", group))
    index = ["# All pages\n", "[Start](UniOS.md)\n"]
    for title, group in groups:
        index += [f"## {title}\n"] + [f"- [{t}]({n}.md): {a[:160]}" for n, t, a in group] + [""]
    pages["README.md"] = "\n".join(index)
    pages["UniOS.md"] = (ROOT / "doc/UniOS.md").read_text("utf-8")
    for folder in plugins.glob("*.koplugin"): # a function named like the program is about the program
        name = ANDROID.get(folder.stem, folder.stem)
        if f"{name}.md" in pages:
            owner[f"program:{folder.stem}"] = owner[f"plugins/{folder.name}/main.lua"] = (0, 0, name)
    pages["where.tsv"] = "".join(f"{p}\t{rank[2]}.md\n" for p, rank in sorted(owner.items()))
    parts = [{"page": f"{n}.md", "title": t, "about": a, "code": sorted(p for p, rank in owner.items() if rank[2] == n)}
             for _, group in groups for n, t, a in group]
    pages["records/parts.record"] = "---record\ntype: docPages\n---\n" + "".join(json.dumps(x, ensure_ascii=False) + "\n" for x in parts)
    pages["records/README.md"] = RECORDS
    pages["chats/README.md"] = "# All chats\n\nThe chats are not part of this copy.\n"
    pages = {n: t.rstrip("\n") + "\n" + FOOT if n.endswith(".md") and "/" not in n else t for n, t in pages.items()}
    papers = next((r / "papers" for r in roots if (r / "papers/papers.tsv").is_file()), None)
    pages["about.md"] = about_page((papers / "papers.tsv").read_text("utf-8") if papers else "")
    out = {n: t.encode() for n, t in pages.items()}
    if papers:
        out.update({f"papers/{f.name}": f.read_bytes() for f in papers.glob("*.pdf")})
    for folder in more:
        out.update({f.relative_to(folder).as_posix(): f.read_bytes() for f in sorted(folder.rglob("*")) if f.is_file()})
    return out


def write(out, files):
    if out.suffix == ".zip":
        out.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            for name in sorted(files):
                info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                z.writestr(info, files[name])
    else:
        for name, data in files.items():
            (out / name).parent.mkdir(parents=True, exist_ok=True)
            (out / name).write_bytes(data)
    print(f"{out}: {len(files)} files, {sum(map(len, files.values()))} bytes")


def cases():
    folder = ROOT / "functions/docPages.function"
    asked, answered = ((folder / f"docPages.{p}").read_text("utf-8").splitlines() for p in ("input", "output"))
    do = {"paths": code_paths, "head": head, "fence": fenced, "title": words}
    for q, a in zip(asked, answered, strict=True):
        what, text = json.loads(q)
        assert do[what](text) == json.loads(a), f"{q}\n got {json.dumps(do[what](text))}\nwant {a}"
    print(f"{len(asked)} cases, all right")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("out", type=Path, nargs="?")
    p.add_argument("--android", type=Path)
    p.add_argument("--more", type=Path, action="append", default=[])
    p.add_argument("--cases", action="store_true")
    a = p.parse_args()
    if a.cases:
        cases()
    elif not a.out:
        sys.exit(__doc__)
    else:
        write(a.out, build([ROOT] + ([a.android] if a.android else []), a.more))
