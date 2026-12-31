#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""record — the `.record` format: state, not pixels.

A recording is a list of entropy frames:

    Φ_0                      the first full snapshot of the screen's UI tree
    Φ_n = Φ_(n−1) + ∂Φ_n     every later frame is only the difference

An entropy frame is written only when information changes, so a screen that sits
still for ten minutes costs one snapshot. Replay rebuilds any frame by adding the
differences back, and renders it as positioned HTML (no pixels stored).

Package layout (a folder, readable by a person and by an LLM):

    name.record/
        manifest.json     what it is, screen size, frame count, duration
        frames.jsonl      one entropy frame per line: {"n", "t", "full"|"delta"}
        replay.html       self-contained player (written by `record.py html`)

Commands:
    python record.py capture name.record            # Android, via adb + uiautomator
    python record.py import name.record dump1.xml dump2.xml ...
    python record.py html name.record                 # writes name.record/replay.html
    python record.py frame name.record 12             # prints Φ_12 as JSON

Capture on the phone itself works from Termux with wireless debugging
(pkg install android-tools; adb pair / adb connect), no root needed.
"""
from __future__ import annotations

import argparse
import html
import json
import re
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ElementTree
from pathlib import Path

# A UI tree is a flat dict: node id -> {parent, kind, x, y, w, h, text, ...}
Tree = dict[str, dict]


# ---------------------------------------------------------------- ∂Φ
def difference(previous: Tree, current: Tree) -> dict:
    """∂Φ_n: what changed from Φ_(n−1) to Φ_n."""
    delta: dict = {}
    removed = [nodeId for nodeId in previous if nodeId not in current]
    if removed:
        delta["remove"] = removed
    added = {nodeId: node for nodeId, node in current.items() if nodeId not in previous}
    if added:
        delta["add"] = added
    changed = {}
    for nodeId, node in current.items():
        if nodeId in previous and node != previous[nodeId]:
            before = previous[nodeId]
            fields = {key: value for key, value in node.items() if before.get(key) != value}
            dropped = [key for key in before if key not in node]
            entry = {"set": fields} if fields else {}
            if dropped:
                entry["unset"] = dropped
            changed[nodeId] = entry
    if changed:
        delta["change"] = changed
    return delta


def addDifference(previous: Tree, delta: dict) -> Tree:
    """Φ_n = Φ_(n−1) + ∂Φ_n."""
    tree = {nodeId: dict(node) for nodeId, node in previous.items()}
    for nodeId in delta.get("remove", []):
        tree.pop(nodeId, None)
    for nodeId, node in delta.get("add", {}).items():
        tree[nodeId] = dict(node)
    for nodeId, entry in delta.get("change", {}).items():
        tree[nodeId].update(entry.get("set", {}))
        for key in entry.get("unset", []):
            tree[nodeId].pop(key, None)
    return tree


# ---------------------------------------------------------------- package
class RecordWriter:
    def __init__(self, folder: Path, width: int, height: int, source: str = "unknown"):
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.framesPath = self.folder / "frames.jsonl"
        self.framesPath.write_text("")
        self.manifest = {"kind": "record", "formula": "Φ_n = Φ_(n−1) + ∂Φ_n",
                         "screen": {"width": width, "height": height},
                         "source": source, "frames": 0, "durationSeconds": 0.0,
                         "skippedUnchanged": 0}
        self.previous: Tree | None = None
        self._writeManifest()

    def append(self, tree: Tree, t: float) -> bool:
        """Add a snapshot taken at time t (seconds). Returns False if nothing changed."""
        if self.previous is None:
            line = {"n": 0, "t": round(t, 3), "full": tree}
        else:
            delta = difference(self.previous, tree)
            if not delta:
                self.manifest["skippedUnchanged"] += 1
                self._writeManifest()
                return False
            line = {"n": self.manifest["frames"], "t": round(t, 3), "delta": delta}
        with self.framesPath.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(line, ensure_ascii=False) + "\n")
        self.previous = tree
        self.manifest["frames"] += 1
        self.manifest["durationSeconds"] = round(t, 3)
        self._writeManifest()
        return True

    def _writeManifest(self) -> None:
        (self.folder / "manifest.json").write_text(
            json.dumps(self.manifest, indent=2, ensure_ascii=False), encoding="utf-8")


class RecordReader:
    def __init__(self, folder: Path):
        self.folder = Path(folder)
        self.manifest = json.loads((self.folder / "manifest.json").read_text(encoding="utf-8"))
        self.lines = [json.loads(line) for line in
                      (self.folder / "frames.jsonl").read_text(encoding="utf-8").splitlines() if line]

    def frame(self, n: int) -> Tree:
        tree: Tree = {}
        for line in self.lines[: n + 1]:
            tree = line["full"] if "full" in line else addDifference(tree, line["delta"])
        return tree

    def __len__(self) -> int:
        return len(self.lines)


# ---------------------------------------------------------------- Android UI tree
_BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")


def _kind(className: str, attributes: dict) -> str:
    name = className.rsplit(".", 1)[-1]
    if "EditText" in name:
        return "input"
    if "Button" in name or attributes.get("clickable") == "true":
        return "button"
    if "Image" in name:
        return "image"
    if attributes.get("text"):
        return "text"
    return "box"


def fromUiautomatorXml(xmlText: str) -> tuple[Tree, int, int]:
    """Turn an `uiautomator dump` into a flat tree. Ids are stable paths, so the
    same element keeps the same id from frame to frame (that is what makes ∂Φ small)."""
    root = ElementTree.fromstring(xmlText)
    tree: Tree = {}
    width = height = 0

    def visit(element, path: str, parent: str | None):
        nonlocal width, height
        children = element.findall("node")
        resources = [child.attrib.get("resource-id", "") for child in children]
        for index, child in enumerate(children):
            attributes = child.attrib
            resource = attributes.get("resource-id", "")
            # a unique resource id names the element by what it is, not where it sits,
            # so inserting a sibling doesn't rename it (keeps ∂Φ small)
            if resource and resources.count(resource) == 1:
                nodeId = f"{path}/#{resource.split('/')[-1]}"
            else:
                nodeId = f"{path}/{index}"
            match = _BOUNDS.match(attributes.get("bounds", ""))
            x1, y1, x2, y2 = (int(v) for v in match.groups()) if match else (0, 0, 0, 0)
            width, height = max(width, x2), max(height, y2)
            node = {"parent": parent, "kind": _kind(attributes.get("class", ""), attributes),
                    "x": x1, "y": y1, "w": x2 - x1, "h": y2 - y1,
                    "app": attributes.get("package", "")}
            for key, field in (("text", "text"), ("content-desc", "description")):
                if attributes.get(key):
                    node[field] = attributes[key]
            if attributes.get("focused") == "true":
                node["focused"] = True
            if attributes.get("selected") == "true" or attributes.get("checked") == "true":
                node["on"] = True
            tree[nodeId] = node
            visit(child, nodeId, nodeId)

    visit(root, "", None)
    return tree, width, height


# ---------------------------------------------------------------- HTML
def treeToHtml(tree: Tree, width: int, height: int) -> str:
    """One frame as absolutely positioned HTML: the data part only, no pixels."""
    parts = [f'<div class="screen" style="width:{width}px;height:{height}px">']
    for nodeId, node in tree.items():
        label = node.get("text") or node.get("description") or ""
        style = f"left:{node['x']}px;top:{node['y']}px;width:{node['w']}px;height:{node['h']}px"
        classes = f"node {node.get('kind', 'box')}" + (" focused" if node.get("focused") else "")
        parts.append(f'<div class="{classes}" data-id="{html.escape(nodeId)}" style="{style}">'
                     f"{html.escape(label)}</div>")
    parts.append("</div>")
    return "".join(parts)


def writeReplayHtml(folder: Path) -> Path:
    reader = RecordReader(folder)
    template = (Path(__file__).with_name("replayTemplate.html")).read_text(encoding="utf-8")
    payload = json.dumps({"manifest": reader.manifest, "frames": reader.lines}, ensure_ascii=False)
    page = template.replace("/*RECORD_DATA*/null", payload.replace("</", "<\\/"))
    target = Path(folder) / "replay.html"
    target.write_text(page, encoding="utf-8")
    return target


# ---------------------------------------------------------------- capture
def captureWithAdb(folder: Path, intervalSeconds: float, maxSeconds: float | None) -> None:
    if shutil.which("adb") is None:
        sys.exit("adb not found. In Termux: pkg install android-tools, then adb pair / adb connect")
    writer = None
    start = time.time()
    print("Recording UI tree. Ctrl+C to stop.")
    try:
        while maxSeconds is None or time.time() - start < maxSeconds:
            dump = subprocess.run(["adb", "exec-out", "uiautomator", "dump", "/dev/tty"],
                                  capture_output=True, text=True).stdout
            xmlText = dump[dump.find("<?xml"): dump.rfind(">") + 1] if "<?xml" in dump else ""
            if xmlText:
                tree, width, height = fromUiautomatorXml(xmlText)
                if writer is None:
                    writer = RecordWriter(folder, width, height, source="adb uiautomator")
                changed = writer.append(tree, time.time() - start)
                print(f"\r{writer.manifest['frames']} entropy frames, "
                      f"{writer.manifest['skippedUnchanged']} unchanged skipped", end="", flush=True)
            time.sleep(intervalSeconds)
    except KeyboardInterrupt:
        pass
    print()


def main() -> None:
    parser = argparse.ArgumentParser(description="The .record format: Φ_n = Φ_(n−1) + ∂Φ_n")
    sub = parser.add_subparsers(dest="command", required=True)
    capture = sub.add_parser("capture", help="record the Android screen's UI tree via adb")
    capture.add_argument("folder", type=Path)
    capture.add_argument("--interval", type=float, default=0.5)
    capture.add_argument("--seconds", type=float)
    imp = sub.add_parser("import", help="build a .record from uiautomator XML dumps")
    imp.add_argument("folder", type=Path)
    imp.add_argument("dumps", nargs="+", type=Path)
    imp.add_argument("--interval", type=float, default=1.0, help="seconds between dumps")
    page = sub.add_parser("html", help="write replay.html into the package")
    page.add_argument("folder", type=Path)
    one = sub.add_parser("frame", help="print Φ_n as JSON")
    one.add_argument("folder", type=Path)
    one.add_argument("n", type=int)
    arguments = parser.parse_args()

    if arguments.command == "capture":
        captureWithAdb(arguments.folder, arguments.interval, arguments.seconds)
    elif arguments.command == "import":
        writer = None
        for index, dump in enumerate(arguments.dumps):
            tree, width, height = fromUiautomatorXml(dump.read_text(encoding="utf-8"))
            writer = writer or RecordWriter(arguments.folder, width, height, source="uiautomator dumps")
            writer.append(tree, index * arguments.interval)
        print(json.dumps(writer.manifest, indent=2, ensure_ascii=False))
    elif arguments.command == "html":
        print(writeReplayHtml(arguments.folder))
    elif arguments.command == "frame":
        print(json.dumps(RecordReader(arguments.folder).frame(arguments.n), indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
