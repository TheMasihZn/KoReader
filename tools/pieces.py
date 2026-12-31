#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""The pieces of UniOS's source, and one package for each (functions/sourcePieces.function). No file is moved: tools/pieces.tsv says
which piece a file belongs to.

    python3 tools/pieces.py list [--files]          every piece with the number and size of its files
    python3 tools/pieces.py of <path>...            the piece of these files
    python3 tools/pieces.py check                   the table is sound; names what fell to "system" by itself
    python3 tools/pieces.py changed <base>          the pieces that differ from the commit the installed base was made of
    python3 tools/pieces.py build <base> <base version> <version> <out> --tool <IntellijCommunityAndroid>/tools/modules.py [--only ID]...
        UniOS-<id>-<version>.qap for each of them, with everything of that piece that changed since the base, and cards.json:
        the description each file gets on Google Drive (title, about, base, needs), which the program Modules reads.

needs: a changed file asks with require("…") for a file of another piece that is new, or uses a name of it that the base's version
does not have. So a piece can come alone whenever the base has all it calls.
Only committed files count. A package is always complete since the base, so a newer one replaces an older one of the same piece.
"""
import argparse
import collections
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = ROOT / "tools/pieces.tsv"
REST = "system"


def git(*a, raw=False):
    out = subprocess.run(["git", "-C", ROOT, *a], check=True, capture_output=True).stdout
    return out if raw else [x for x in out.decode().split("\0") if x]


def runs(path):
    """Is it part of the running program? The same as isRuntime in IntellijCommunityAndroid/koreader/build.gradle.kts."""
    return path.startswith(("frontend/", "plugins/", "resources/")) or "/" not in path and path.endswith(".lua")


def spread(pattern):
    m = re.search(r"\{([^{}]*)\}", pattern)
    return [q for x in m[1].split(",") for q in spread(pattern[:m.start()] + x + pattern[m.end():])] if m else [pattern]


def table(text):
    """{ id: title }, [ (pattern, id) ] with the longest pattern first."""
    titles, patterns = {}, {}
    for line in text.splitlines():
        if not line or line.startswith("#"):
            continue
        name, title, where = (line.split("\t") + [""])[:3]
        if not re.fullmatch(r"[a-z][A-Za-z0-9]*", name) or name in titles or name == "base":
            raise SystemExit(f"not a piece's name, or there twice: {name}")
        titles[name] = title
        for p in (q for x in where.split() for q in spread(x)):
            if patterns.setdefault(p, name) != name:
                raise SystemExit(f"{p} belongs to {patterns[p]} and to {name}")
    return titles, sorted(patterns.items(), key=lambda x: (-len(x[0].rstrip("*")), x[0]))


def fits(path, pattern):
    return path.startswith(pattern.rstrip("*")) if pattern.endswith(("*", "/")) else path == pattern


def piece(path, patterns):
    for p, name in patterns:
        if fits(path, p):
            return name
    m = re.match(r"plugins/([A-Za-z0-9]+)\.koplugin/", path)
    return m[1][0].lower() + m[1][1:] if m else REST


def module_file(name, files):
    """The file that require("name") loads, as KOReader's package.path finds it; None when it is none of these."""
    path = name.replace(".", "/") if "/" not in name else name
    return next((p for p in (f"frontend/{path}.lua", f"{path}.lua") if p in files), None)


def names(text):
    return set(re.findall(r"[.:]\s*([A-Za-z_]\w*)", text))


def needs(files, texts, before, patterns):
    """{ piece: set of pieces }. files: the changed ones; texts: { path: text } of the Lua files among them; before: the same in the
    base, without those that are new."""
    out = collections.defaultdict(set)
    for path, text in texts.items():
        me = piece(path, patterns)
        beside = path.rsplit("/", 1)[0] + "/" if path.startswith("plugins/") else None
        for name in re.findall(r"""require\s*\(?\s*["']([^"']+)["']""", text):
            if beside and beside + name + ".lua" in files:
                continue
            f = module_file(name, files)
            if f and piece(f, patterns) != me and (f not in before or names(text) & (names(texts[f]) - names(before[f]))):
                out[me].add(piece(f, patterns))
    return out


def changed(base, patterns):
    """{ piece: ([files], [deleted]) } since the commit base."""
    out = collections.defaultdict(lambda: ([], []))
    fields = git("diff", "--name-status", "--no-renames", "-z", base, "HEAD")
    for kind, path in zip(fields[::2], fields[1::2]):
        if runs(path):
            out[piece(path, patterns)][kind == "D"].append(path)
    return out


def content(path, at="HEAD", raw=False):
    b = git("show", f"{at}:{path}", raw=True)
    return b if raw else b.decode("utf-8", "replace")


def build(a, titles, patterns):
    diff = changed(a.base, patterns)
    wanted = set(a.only or diff)
    if wanted - set(diff):
        raise SystemExit(f"nothing changed in {', '.join(sorted(wanted - set(diff)))}")
    files = {f for fs, _ in diff.values() for f in fs}
    lua = [f for f in files if f.endswith(".lua")]
    old = set(git("ls-tree", "-r", "--name-only", "-z", a.base))
    ask = needs(files, {f: content(f) for f in lua}, {f: content(f, a.base) for f in lua if f in old}, patterns)
    left = {n for w in wanted for n in ask[w]} - wanted
    cards = {}
    for name in sorted(wanted):
        fs, gone = diff[name]
        with tempfile.TemporaryDirectory() as t:
            (Path(t) / "tree").mkdir()
            for f in fs:
                to = Path(t) / "tree" / f
                to.parent.mkdir(parents=True, exist_ok=True)
                to.write_bytes(content(f, raw=True))
            if not fs:
                raise SystemExit(f"{name} only lost files ({', '.join(gone)}): put them into the next base")
            title = titles.get(name, name)
            about = f"{len(fs)} files" + (f", {len(gone)} taken away" if gone else "")
            subprocess.run([sys.executable, a.tool, "make", name, a.version, t, a.out, "--title", title, "--about", about, "--base", a.base_version,
                            *(x for g in gone for x in ("--delete", g))], check=True)
            cards[f"UniOS-{name}-{a.version}.qap"] = {"title": title, "about": about, "base": a.base_version, "needs": {n: a.version for n in sorted(ask[name])}}
    (Path(a.out) / "cards.json").write_text(json.dumps(cards, ensure_ascii=False, indent=1) + "\n", "utf-8")
    if left:
        print(f"these need {', '.join(sorted(left))} too, which --only left out")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="do", required=True)
    sub.add_parser("list").add_argument("--files", action="store_true")
    sub.add_parser("of").add_argument("path", nargs="+")
    sub.add_parser("check")
    sub.add_parser("changed").add_argument("base")
    b = sub.add_parser("build")
    for x in ("base", "base_version", "version", "out"):
        b.add_argument(x)
    b.add_argument("--tool", required=True)
    b.add_argument("--only", action="append")
    a = p.parse_args()
    titles, patterns = table(TABLE.read_text("utf-8"))
    if a.do == "of":
        for f in a.path:
            print(piece(f, patterns), f, sep="\t")
    elif a.do == "build":
        build(a, titles, patterns)
    elif a.do == "changed":
        for name, (fs, gone) in sorted(changed(a.base, patterns).items()):
            print(f"{name}\t{len(fs)} changed\t{len(gone)} taken away")
    else:
        sizes = {}
        for line in git("ls-tree", "-r", "-l", "-z", "HEAD"):
            about, path = line.split("\t", 1)
            if runs(path) and about.split()[1] == "blob":
                sizes[path] = int(about.split()[3])
        by = collections.defaultdict(list)
        for f in sorted(sizes):
            by[piece(f, patterns)].append(f)
        if a.do == "list":
            for name, fs in sorted(by.items()):
                print(f"{name}\t{titles.get(name, name)}\t{len(fs)} files\t{sum(map(sizes.get, fs)) / 1024:.0f} KB")
                if a.files:
                    print("\n".join("  " + f for f in fs))
        else:
            idle = [q for q, _ in patterns if not any(fits(f, q) for f in sizes)]
            print(f"{len(sizes)} files in {len(by)} pieces")
            if idle:
                print("patterns without a file: " + ", ".join(idle))
            rest = [f for f in by[REST] if f.startswith("frontend/apps/kos/")]
            print(f"of UniOS's own files in {REST}, because no line names them: " + (", ".join(Path(f).name for f in rest) or "none"))
            sys.exit(1 if idle else 0)


if __name__ == "__main__":
    main()
