#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""touchChannels — every finger, touch and gaze point as channels of entropy frames.

A *channel* is one stream of points on a surface (a screen, a camera image):
    touch   fingers on a touchscreen (pointer ids)
    camera  fingers seen in a camera recording (21 hand landmarks per hand)
    gaze    where the eyes are looking (Gaze Screen)
    muscle  whole muscles and the order they contract (muscles.py), and body
            joint angles: not points but named nodes, stored the same way

Rules (Masih, 2026-12-19):
  * a device may open as many channels as it wants;
  * channels may overlap: the same finger can be in several channels at once;
  * one channel is shared between devices through the shared folder Q:
    the gaze channel, so every device knows where you are looking on any screen.

Each channel is stored as a `.record` (mySpace/recordFormat): an entropy frame
Φ_n = Φ_(n−1) + ∂Φ_n is written only when a point moved, appeared or vanished.
In Q every device writes only its own file (one writer per file, so the shared
folder never has two devices fighting over the same file); readers merge all
devices' files by time.
"""
from __future__ import annotations

import json
import math
import os
import socket
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import record  # noqa: E402

KINDS = ("touch", "camera", "gaze", "muscle")
SHARED_KINDS = ("gaze",)


def defaultQ() -> Path:
    """The shared folder Q. UNIOS_Q overrides; the default path is a guess."""
    return Path(os.environ.get("UNIOS_Q", Path.home() / "storage" / "shared" / "Q"))


def deviceName() -> str:
    return os.environ.get("UNIOS_DEVICE", socket.gethostname())


@dataclass
class Point:
    """One point on a surface, x and y in 0..1 of that surface."""
    id: str
    x: float
    y: float
    extra: dict = field(default_factory=dict)   # pressure, z depth, confidence, which screen…


@dataclass
class Channel:
    name: str
    kind: str
    surface: str                       # which screen or camera the coordinates belong to
    folder: Path
    device: str = ""                   # empty = this device (UNIOS_DEVICE or the host name)
    space: str = "surface2d"           # "surface2d": x, y in 0..1 of a screen or camera image;
                                       # "world3d": x, y, z in metres in the world (glasses, room, body)
    camera: str = ""                   # which camera saw it, when it is not the screen's own (e.g. "glasses.eye")
    precision: int = 4                 # 4 decimals ≈ 0.1 px on a 1080 px screen: jitter below it is not news
    writer: record.RecordWriter | None = None
    started: float = 0.0

    def __post_init__(self):
        if self.kind not in KINDS:
            raise ValueError(f"kind must be one of {KINDS}")
        if self.space not in ("surface2d", "world3d"):
            raise ValueError("space must be surface2d or world3d")
        self.device = self.device or deviceName()
        self.started = time.time()
        stamp = time.strftime("%Y%m%dT%H%M%S", time.gmtime(self.started))
        path = Path(self.folder) / f"{self.name}.{self.device}.{stamp}.record"
        self.writer = record.RecordWriter(path, 1, 1, source=f"touchChannels/{self.kind}")
        self.writer.manifest.update({"channel": self.name, "kind": self.kind, "surface": self.surface,
                                     "device": self.device, "startedEpoch": self.started,
                                     "space": self.space, "camera": self.camera,
                                     "coordinates": "x, y in 0..1 of the surface" if self.space == "surface2d"
                                     else "x, y, z in metres in the world"})
        self.writer._writeManifest()

    @property
    def path(self) -> Path:
        return self.writer.folder

    def push(self, points: list[Point], t: float | None = None) -> bool:
        """The points on this channel right now. Returns True if an entropy frame was written."""
        t = time.time() if t is None else t
        tree = {}
        for point in points:
            node = {"x": round(point.x, self.precision), "y": round(point.y, self.precision)}
            node.update({k: (round(v, self.precision) if isinstance(v, float) else v)
                         for k, v in point.extra.items()})
            tree[point.id] = node
        return self.writer.append(tree, t - self.started)

    def pushNodes(self, nodes: dict[str, dict], t: float | None = None) -> bool:
        """Named nodes without a position (muscles, joint angles). Same entropy-frame rule."""
        t = time.time() if t is None else t
        tree = {name: {k: (round(v, self.precision) if isinstance(v, float) else v) for k, v in node.items()}
                for name, node in nodes.items()}
        return self.writer.append(tree, t - self.started)


class ChannelHub:
    """All channels of this device. Events are routed to every channel whose
    filter accepts them, so channels overlap freely."""

    def __init__(self, localFolder: Path, qFolder: Path | None = None, device: str = ""):
        self.device = device
        self.localFolder = Path(localFolder)
        self.qFolder = Path(qFolder) if qFolder else defaultQ()
        self.channels: dict[str, tuple[Channel, callable]] = {}

    def open(self, name: str, kind: str, surface: str, accepts=lambda point: True,
             space: str = "surface2d", camera: str = "") -> Channel:
        folder = (self.qFolder / "channels") if kind in SHARED_KINDS else (self.localFolder / "channels")
        channel = Channel(name, kind, surface, folder, device=self.device, space=space, camera=camera)
        self.channels[name] = (channel, accepts)
        return channel

    def push(self, kind: str, surface: str, points: list[Point], t: float | None = None) -> list[str]:
        written = []
        for name, (channel, accepts) in self.channels.items():
            if channel.kind == kind and channel.surface == surface:
                chosen = [point for point in points if accepts(point)]
                if channel.push(chosen, t):
                    written.append(name)
        return written


# ---------------------------------------------------------------- reading
def readChannel(path: Path) -> list[dict]:
    """Every entropy frame of one channel file as {t (epoch), device, surface, points}."""
    reader = record.RecordReader(path)
    manifest = reader.manifest
    frames, tree = [], {}
    for line in reader.lines:
        tree = line["full"] if "full" in line else record.addDifference(tree, line["delta"])
        frames.append({"t": manifest["startedEpoch"] + line["t"], "device": manifest["device"],
                       "surface": manifest["surface"], "channel": manifest["channel"],
                       "points": tree})
    return frames


def mergeShared(qFolder: Path | None, channelName: str) -> list[dict]:
    """The shared channel as one timeline: every device's file in Q, merged by time."""
    folder = (Path(qFolder) if qFolder else defaultQ()) / "channels"
    frames = []
    for path in sorted(folder.glob(f"{channelName}.*.record")):
        frames += readChannel(path)
    return sorted(frames, key=lambda frame: frame["t"])


def stateAt(frames: list[dict], t: float) -> dict:
    """Per device, the last frame at or before t (the latest known state of each device)."""
    latest = {}
    for frame in frames:
        if frame["t"] > t:
            break
        latest[frame["device"]] = frame
    return latest


# ---------------------------------------------------------------- uses
def entropyBits(frames: list[dict], maxPerPoint: float = 4.0) -> float:
    """Conservative entropy credit of a channel: each point that moved by Δ
    (in units of 1/10000 of the surface) gives at most log2(Δ+1)/2 bits, ≤ 4.
    The same rule as procRandom, applied to fingers."""
    bits, previous = 0.0, {}
    for frame in frames:
        for pointId, node in frame["points"].items():
            if pointId in previous:
                old = previous[pointId]
                delta = math.hypot(node["x"] - old["x"], node["y"] - old["y"]) * 10_000
                bits += min(maxPerPoint, math.log2(delta + 1) / 2)
        previous = frame["points"]
    return bits


def tapsWithGaze(touchFrames: list[dict], gazeFrames: list[dict], device: str,
                 windowSeconds: float = 0.15) -> list[dict]:
    """Calibration pairs for Gaze Screen: when a finger lands on a screen, the
    eyes were almost certainly on that spot. Pair every touch-down with the
    gaze channel's eye features from the same device just before it."""
    pairs, before = [], set()
    for frame in touchFrames:
        now = set(frame["points"])
        for pointId in now - before:                       # a finger just landed
            tap = frame["points"][pointId]
            candidates = [g for g in gazeFrames
                          if g["device"] == device and frame["t"] - windowSeconds <= g["t"] <= frame["t"]]
            if candidates:
                eyes = candidates[-1]["points"]
                pairs.append({"t": frame["t"], "screen": (tap["x"], tap["y"]), "eyes": eyes})
        before = now
    return pairs


if __name__ == "__main__":
    print(__doc__)
