# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Tests for gazeCalibration with a simulated eye: known (nonlinear) eye response + noise."""
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from gazeCalibration import GazeCalibration, calibrationPoints  # noqa: E402

W, H = 1080, 2340


def simulatedEyes(x, y, head, rng, noise=0.004):
    """What the camera 'sees': iris offsets depend on where you look and on head pose."""
    yaw, pitch, distance = head
    u = (x / W - 0.5) * 0.6 / distance - yaw * 0.3 + 0.05 * (x / W) ** 2
    v = (y / H - 0.5) * 0.4 / distance - pitch * 0.3
    left = (u - 0.02 + rng.normal(0, noise), v + rng.normal(0, noise))
    right = (u + 0.02 + rng.normal(0, noise), v + rng.normal(0, noise))
    return left, right


class GazeCalibrationTests(unittest.TestCase):
    def setUp(self):
        self.rng = np.random.default_rng(1)
        self.calibration = GazeCalibration(W, H)
        poses = [(0, 0, 1.0), (0.1, -0.05, 0.8), (-0.1, 0.05, 1.3)]   # angles and distances
        for head in poses:
            for point in calibrationPoints(W, H, grid=4):
                left, right = simulatedEyes(*point, head, self.rng)
                self.calibration.add(left, right, head, point)
        self.assertTrue(all(self.calibration.fit().values()))

    def meanError(self, mode="both"):
        errors = []
        for _ in range(200):
            x, y = self.rng.uniform(50, W - 50), self.rng.uniform(50, H - 50)
            head = (self.rng.uniform(-0.1, 0.1), self.rng.uniform(-0.05, 0.05), self.rng.uniform(0.8, 1.3))
            left, right = simulatedEyes(x, y, head, self.rng)
            if mode == "left":
                right = None
            guess = self.calibration.predict(left, right, head)
            self.assertEqual(guess["map"], mode)
            errors.append(np.hypot(guess["x"] - x, guess["y"] - y))
        return float(np.mean(errors))

    def test_interpolatesBetweenPoints(self):
        self.assertLess(self.meanError(), 0.05 * H)

    def test_oneEyeFallback(self):
        self.assertLess(self.meanError("left"), 0.08 * H)

    def test_noEyesIsOutsideTrackedZone(self):
        self.assertIsNone(self.calibration.predict(None, None, (0, 0, 1)))

    def test_saveAndLoadKeepsTheMap(self):
        left, right = simulatedEyes(500, 900, (0, 0, 1), self.rng)
        before = self.calibration.predict(left, right, (0, 0, 1))
        with tempfile.TemporaryDirectory() as folder:
            self.calibration.save(Path(folder) / "map.json")
            after = GazeCalibration.load(Path(folder) / "map.json").predict(left, right, (0, 0, 1))
        self.assertAlmostEqual(before["x"], after["x"], places=6)

    def test_refineFromTapsReducesError(self):
        baseline = self.meanError()
        for _ in range(60):
            x, y = self.rng.uniform(50, W - 50), self.rng.uniform(50, H - 50)
            head = (self.rng.uniform(-0.1, 0.1), self.rng.uniform(-0.05, 0.05), self.rng.uniform(0.8, 1.3))
            left, right = simulatedEyes(x, y, head, self.rng)
            self.calibration.refine(left, right, head, (x, y))
        self.assertLessEqual(self.meanError(), baseline * 1.05)


if __name__ == "__main__":
    unittest.main()
