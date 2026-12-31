#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""gazeCalibration — the calibration map with interpolation, for Gaze Screen.

Not a black box: a continuous, predictable map from what the camera sees of the
eyes to a point on this device's screen.

Input per sample (e.g. from MediaPipe Iris / Face Landmarker):
    leftEye, rightEye   (u, v) iris position inside the eye opening, or None if
                        that eye isn't visible
    head                (yaw, pitch, distance) — head pose and how far the face is
                        (distance can be the iris size in the image)

Setup: look at points over the screen (corners, edges, centre) at several
distances and angles → `add()` each pair → `fit()`.
After setup: every confirmed look (a tap exactly where the gaze was) is
`refine()`d in, so the map keeps correcting itself.

Eye-visibility boundary: with both eyes visible it uses both; with one it falls
back to a one-eye map; with none it returns None (outside the tracked zone).
"""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

Eye = tuple[float, float] | None


def _features(eyes: list[tuple[float, float]], head: tuple[float, float, float]) -> np.ndarray:
    """Second-order polynomial features of eye position and head pose."""
    values = [value for eye in eyes for value in eye] + list(head)
    base = np.array(values, dtype=float)
    pairs = [base[i] * base[j] for i in range(len(base)) for j in range(i, len(base))]
    return np.concatenate([[1.0], base, pairs])


@dataclass
class _Map:
    which: str                                   # "both", "left", "right"
    rows: list = field(default_factory=list)
    targets: list = field(default_factory=list)
    weights: list = field(default_factory=list)
    coefficients: np.ndarray | None = None

    def add(self, row, target, weight):
        self.rows.append(row); self.targets.append(target); self.weights.append(weight)

    def fit(self, ridge: float = 1e-3) -> bool:
        if len(self.rows) < 4:
            return False
        a = np.array(self.rows); b = np.array(self.targets); w = np.sqrt(np.array(self.weights))[:, None]
        aw, bw = a * w, b * w
        # ridge-regularised least squares keeps the map smooth between points
        self.coefficients = np.linalg.solve(aw.T @ aw + ridge * np.eye(a.shape[1]), aw.T @ bw)
        return True

    def predict(self, row):
        return None if self.coefficients is None else row @ self.coefficients


class GazeCalibration:
    def __init__(self, screenWidth: int, screenHeight: int):
        self.screen = (screenWidth, screenHeight)
        self.maps = {name: _Map(name) for name in ("both", "left", "right")}

    def _rows(self, leftEye: Eye, rightEye: Eye, head):
        rows = {}
        if leftEye is not None and rightEye is not None:
            rows["both"] = _features([leftEye, rightEye], head)
        if leftEye is not None:
            rows["left"] = _features([leftEye], head)
        if rightEye is not None:
            rows["right"] = _features([rightEye], head)
        return rows

    def add(self, leftEye: Eye, rightEye: Eye, head, screenPoint, weight: float = 1.0) -> None:
        x, y = screenPoint
        target = (x / self.screen[0], y / self.screen[1])        # learn in 0..1 screen units
        for name, row in self._rows(leftEye, rightEye, head).items():
            self.maps[name].add(row, target, weight)

    def fit(self) -> dict:
        return {name: m.fit() for name, m in self.maps.items()}

    def refine(self, leftEye: Eye, rightEye: Eye, head, confirmedPoint, weight: float = 2.0) -> None:
        """A tap where the gaze was is a free calibration pair; weigh it a bit more."""
        self.add(leftEye, rightEye, head, confirmedPoint, weight)
        self.fit()

    def predict(self, leftEye: Eye, rightEye: Eye, head):
        """Screen point in pixels, the map used, or None outside the tracked zone."""
        rows = self._rows(leftEye, rightEye, head)
        for name in ("both", "left", "right"):
            if name in rows and self.maps[name].coefficients is not None:
                u, v = self.maps[name].predict(rows[name])
                x = float(np.clip(u, 0, 1) * self.screen[0])
                y = float(np.clip(v, 0, 1) * self.screen[1])
                return {"x": x, "y": y, "map": name}
        return None

    # ---- the map is one small JSON file, transferable to any device of the same model
    def save(self, path: Path) -> None:
        Path(path).write_text(json.dumps({
            "screen": self.screen,
            "maps": {n: {"rows": m.rows and np.array(m.rows).tolist(), "targets": m.targets,
                         "weights": m.weights} for n, m in self.maps.items()}}))

    @classmethod
    def load(cls, path: Path) -> "GazeCalibration":
        data = json.loads(Path(path).read_text())
        calibration = cls(*data["screen"])
        for name, stored in data["maps"].items():
            m = calibration.maps[name]
            m.rows = [np.array(r) for r in (stored["rows"] or [])]
            m.targets, m.weights = [tuple(t) for t in stored["targets"]], stored["weights"]
            m.fit()
        return calibration


def calibrationPoints(width: int, height: int, grid: int = 4, margin: float = 0.04):
    """Corners, edges and inside: a grid×grid layout of dots to look at."""
    xs = np.linspace(margin, 1 - margin, grid) * width
    ys = np.linspace(margin, 1 - margin, grid) * height
    return [(float(x), float(y)) for y in ys for x in xs]
