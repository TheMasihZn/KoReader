# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Tests for touchChannels and handTrack.  Run: python3 -m unittest discover -s tools/touchChannels"""
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import handTrack  # noqa: E402
from touchChannels import ChannelHub, Point, entropyBits, mergeShared, readChannel, stateAt, tapsWithGaze  # noqa: E402


class ChannelTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        root = Path(self.temp.name)
        self.q = root / "Q"
        self.foldA = ChannelHub(root / "fold50", self.q, device="fold50")
        self.foldB = ChannelHub(root / "fold51", self.q, device="fold51")

    def tearDown(self):
        self.temp.cleanup()

    def test_channelsOverlap(self):
        everything = self.foldA.open("allFingers", "touch", "screen")
        leftHalf = self.foldA.open("leftHalf", "touch", "screen", accepts=lambda p: p.x < 0.5)
        written = self.foldA.push("touch", "screen", [Point("0", 0.2, 0.3), Point("1", 0.8, 0.3)], t=100.0)
        self.assertEqual(sorted(written), ["allFingers", "leftHalf"])
        self.assertEqual(set(readChannel(everything.path)[0]["points"]), {"0", "1"})
        self.assertEqual(set(readChannel(leftHalf.path)[0]["points"]), {"0"})       # same finger 0 in both

    def test_stillFingerWritesNothing(self):
        channel = self.foldA.open("fingers", "touch", "screen")
        self.assertTrue(channel.push([Point("0", 0.5, 0.5)], 1.0))
        self.assertFalse(channel.push([Point("0", 0.50001, 0.5)], 2.0))           # below precision: not news
        self.assertTrue(channel.push([Point("0", 0.6, 0.5)], 3.0))
        self.assertEqual(channel.writer.manifest["frames"], 2)

    def test_gazeChannelIsSharedThroughQ(self):
        gazeA = self.foldA.open("gaze", "gaze", "screen")
        gazeB = self.foldB.open("gaze", "gaze", "screen")
        self.assertTrue(str(gazeA.path).startswith(str(self.q)))
        self.assertNotEqual(gazeA.path, gazeB.path)                                 # one writer per file
        gazeA.push([Point("gaze", 0.1, 0.1)], gazeA.started + 1)
        gazeB.push([Point("gaze", 0.9, 0.9)], gazeB.started + 2)
        gazeA.push([Point("gaze", 0.2, 0.1)], gazeA.started + 3)
        timeline = mergeShared(self.q, "gaze")
        self.assertEqual([frame["device"] for frame in timeline], ["fold50", "fold51", "fold50"])
        latest = stateAt(timeline, timeline[-1]["t"])
        self.assertEqual(latest["fold51"]["points"]["gaze"]["x"], 0.9)
        self.assertEqual(latest["fold50"]["points"]["gaze"]["x"], 0.2)

    def test_tapsBecomeGazeCalibrationPairs(self):
        touch = self.foldA.open("fingers", "touch", "screen")
        gaze = self.foldA.open("gaze", "gaze", "screen")
        t0 = touch.started
        gaze.push([Point("leftEye", 0.31, 0.52), Point("rightEye", 0.33, 0.52)], t0 + 0.95)
        touch.push([Point("0", 0.7, 0.2)], t0 + 1.0)                               # finger lands
        touch.push([Point("0", 0.72, 0.21)], t0 + 1.1)                             # moves: not a new tap
        pairs = tapsWithGaze(readChannel(touch.path), readChannel(gaze.path), "fold50")
        self.assertEqual(len(pairs), 1)
        self.assertEqual(pairs[0]["screen"], (0.7, 0.2))
        self.assertIn("leftEye", pairs[0]["eyes"])

    def test_fingersGiveEntropy(self):
        channel = self.foldA.open("fingers", "touch", "screen")
        for i in range(20):
            channel.push([Point("0", 0.3 + 0.01 * (i % 7), 0.4 + 0.013 * (i % 5))], channel.started + i)
        self.assertGreater(entropyBits(readChannel(channel.path)), 10)


class HandTrackTests(unittest.TestCase):
    def test_21NamedLandmarksPerHand(self):
        self.assertEqual(len(handTrack.LANDMARKS), 21)
        points = handTrack.handsToPoints([{"side": "right", "landmarks": [(0.5, 0.5, 0.0)] * 21}])
        self.assertIn("right.index.tip", [p.id for p in points])

    def test_videoWithFakeDetector(self):
        import subprocess
        with tempfile.TemporaryDirectory() as folder:
            video = Path(folder) / "hand.mp4"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=duration=2:size=160x120:rate=10",
                            "-pix_fmt", "yuv420p", str(video)], check=True)

            def fakeDetect(rgb, milliseconds):          # the hand holds still for 1 s, then the index tip moves
                tip = 0.5 if milliseconds < 1000 else 0.5 + milliseconds / 100_000
                landmarks = [(0.4, 0.6, 0.0)] * 8 + [(tip, 0.3, 0.0)] + [(0.4, 0.6, 0.0)] * 12
                return [{"side": "right", "landmarks": landmarks}]

            channel = handTrack.trackVideo(video, Path(folder) / "channels", fakeDetect)
            manifest = channel.writer.manifest
            self.assertEqual(manifest["videoFrames"], 20)
            self.assertLess(manifest["frames"], 15)                 # the still second cost one frame
            self.assertGreaterEqual(manifest["skippedUnchanged"], 8)


if __name__ == "__main__":
    unittest.main()


class MuscleTests(unittest.TestCase):
    @staticmethod
    def hand(bend):
        """A flat hand along +y; `bend` degrees curls the index finger's last two joints."""
        import math
        points = [(0.5, 0.9, 0.0)] + [(0.5, 0.9, 0.0)] * 20
        for finger, x in zip(range(5), (0.35, 0.45, 0.5, 0.55, 0.6)):
            base = 1 + finger * 4
            for joint in range(4):
                points[base + joint] = (x, 0.8 - 0.07 * joint, 0.0)
        r = math.radians(bend)
        mx, my, _ = points[6]
        for k, joint in enumerate((7, 8), start=1):
            points[joint] = (mx, my - 0.07 * k * math.cos(r), 0.07 * k * math.sin(r))
        return [{"side": "right", "landmarks": points}]

    def test_bendingSelectsTheWholeFlexorThenOrder(self):
        from muscles import MuscleTracker
        tracker = MuscleTracker()
        tracker.step(0.0, hands=self.hand(0))
        out = tracker.step(0.1, hands=self.hand(60), blendshapes={"mouthSmileLeft": 0.8, "jawOpen": 0.1})
        self.assertIn("right Flexor digitorum superficialis muscle", out)
        self.assertIn("left Zygomaticus major muscle", out)
        self.assertNotIn("Digastric muscle", out)                 # 0.1 is below the threshold
        later = tracker.step(0.2, hands=self.hand(60), blendshapes={"mouthSmileLeft": 0.8, "jawOpen": 0.9})
        self.assertEqual(later["Digastric muscle"]["order"], 2)   # contracted after the smile
        self.assertEqual(later["left Zygomaticus major muscle"]["order"], 1)

    def test_straighteningIsTheExtensor(self):
        from muscles import MuscleTracker
        tracker = MuscleTracker()
        tracker.step(0.0, hands=self.hand(70))
        out = tracker.step(0.1, hands=self.hand(0))
        self.assertIn("right Extensor indicis muscle", out)

    def test_elbowAngle(self):
        from muscles import MuscleTracker, poseAngles
        pose = [(0.0, 0.0, 0.0)] * 33
        pose[11], pose[13], pose[15] = (0.5, 0.3, 0), (0.5, 0.5, 0), (0.5, 0.7, 0)     # straight arm
        self.assertAlmostEqual(poseAngles(pose)["left.elbow"], 180.0, places=3)
        tracker = MuscleTracker()
        tracker.step(0.0, pose=pose)
        bent = list(pose); bent[15] = (0.7, 0.5, 0)                                    # forearm at 90°
        out = tracker.step(0.1, pose=bent)
        self.assertIn("left Biceps brachii muscle", out)


class GlassesTests(unittest.TestCase):
    """Future plan: glasses with an eye camera and a world camera. The format already carries it."""
    def test_gazeOnTheWorldCameraImage(self):
        with tempfile.TemporaryDirectory() as root:
            hub = ChannelHub(Path(root) / "glasses", Path(root) / "Q", device="glasses")
            gaze = hub.open("gaze", "gaze", "glasses.worldCamera", camera="glasses.eye")
            gaze.push([Point("gaze", 0.42, 0.61, {"z": 1.8})], gaze.started + 0.5)     # z: metres to the fixation
            frame = mergeShared(Path(root) / "Q", "gaze")[0]
            self.assertEqual(frame["surface"], "glasses.worldCamera")
            self.assertEqual(frame["points"]["gaze"]["z"], 1.8)

    def test_contactPointsInWorld3d(self):
        with tempfile.TemporaryDirectory() as root:
            hub = ChannelHub(Path(root) / "room", Path(root) / "Q", device="room")
            body = hub.open("bodyContacts", "touch", "room", space="world3d")
            body.push([Point("right.palm", 1.20, 0.85, {"z": 0.40})], body.started + 1)
            self.assertEqual(readChannel(body.path)[0]["points"]["right.palm"]["z"], 0.4)
            self.assertEqual(body.writer.manifest["space"], "world3d")


class GazeTrackTests(unittest.TestCase):
    def test_faceFrameFeedsGazeAndMuscles(self):
        import gazeTrack
        from muscles import MuscleTracker
        landmarks = [(0.5, 0.5, 0.0)] * 478
        def put(i, x, y): landmarks[i] = (x, y, 0.0)
        put(33, 0.30, 0.40); put(133, 0.40, 0.40); put(159, 0.35, 0.38); put(145, 0.35, 0.42); put(468, 0.37, 0.41)
        put(263, 0.70, 0.40); put(362, 0.60, 0.40); put(386, 0.65, 0.38); put(374, 0.65, 0.42); put(473, 0.67, 0.41)
        put(1, 0.5, 0.5)
        left = gazeTrack.eyeFeature(landmarks, gazeTrack.LEFT)
        self.assertAlmostEqual(left[0], 0.7, places=6)
        with tempfile.TemporaryDirectory() as root:
            hub = ChannelHub(Path(root) / "laptop", Path(root) / "Q", device="laptop")
            gaze = hub.open("gaze", "gaze", "screen")
            face = hub.open("faceMuscles", "muscle", "screen")
            gazeTrack.step({"landmarks": landmarks, "blendshapes": {"mouthSmileLeft": 0.9}},
                           None, gaze, face, MuscleTracker(), gaze.started + 1)
            frame = mergeShared(Path(root) / "Q", "gaze")[0]
            self.assertIn("leftEye", frame["points"])
            self.assertIn("left Zygomaticus major muscle", readChannel(face.path)[0]["points"])
