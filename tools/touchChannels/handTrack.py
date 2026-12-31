#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""handTrack — track the fingers in any camera recording into a camera channel.

    python handTrack.py recording.mp4 --model hand_landmarker.task

Every video frame goes through MediaPipe's hand landmarker (21 points per hand:
wrist plus 4 joints on each finger). The points become a `camera` channel
(touchChannels): an entropy frame is written only when a finger moved, so a
still hand costs nothing.

The model file is downloaded once (on the laptop, or by GitHub Actions):
    https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task
    pip install mediapipe opencv-python-headless
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from muscles import MuscleTracker  # noqa: E402
from touchChannels import Channel, Point  # noqa: E402

# MediaPipe's landmark order, named so the record says what each point is
FINGERS = ["thumb", "index", "middle", "ring", "little"]
JOINTS = ["base", "middle", "upper", "tip"]
LANDMARKS = ["wrist"] + [f"{finger}.{joint}" for finger in FINGERS for joint in JOINTS]


def handsToPoints(hands: list[dict]) -> list[Point]:
    """hands: [{"side": "left"|"right", "landmarks": [(x, y, z), ×21], "score": s}]"""
    points = []
    for hand in hands:
        for name, (x, y, z) in zip(LANDMARKS, hand["landmarks"]):
            points.append(Point(f"{hand['side']}.{name}", x, y, {"z": z}))
    return points


def mediapipeDetector(modelPath: Path):
    """Returns detect(rgbFrame, milliseconds) -> hands, using MediaPipe Tasks in video mode."""
    import mediapipe as mp
    from mediapipe.tasks.python import BaseOptions
    from mediapipe.tasks.python.vision import HandLandmarker, HandLandmarkerOptions, RunningMode
    landmarker = HandLandmarker.create_from_options(HandLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=str(modelPath)),
        running_mode=RunningMode.VIDEO, num_hands=2))

    def detect(rgb, milliseconds: int) -> list[dict]:
        result = landmarker.detect_for_video(mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb), milliseconds)
        hands = []
        for landmarks, handedness in zip(result.hand_landmarks, result.handedness):
            hands.append({"side": handedness[0].category_name.lower(), "score": handedness[0].score,
                          "landmarks": [(p.x, p.y, p.z) for p in landmarks]})
        return hands
    return detect


def trackVideo(video: Path, output: Path, detect, surface: str | None = None,
               withMuscles: bool = True) -> Channel:
    """Run a detector over every frame of a video into one camera channel, and
    (withMuscles) a second, overlapping muscle channel: which whole muscles
    contracted, in what order."""
    import cv2
    capture = cv2.VideoCapture(str(video))
    fps = capture.get(cv2.CAP_PROP_FPS) or 30.0
    channel = Channel(f"fingers.{video.stem}", "camera", surface or video.name, output)
    muscleChannel = Channel(f"muscles.{video.stem}", "muscle", surface or video.name, output) if withMuscles else None
    tracker = MuscleTracker()
    index = 0
    while True:
        ok, frame = capture.read()
        if not ok:
            break
        milliseconds = int(index * 1000 / fps)
        hands = detect(cv2.cvtColor(frame, cv2.COLOR_BGR2RGB), milliseconds)
        t = channel.started + milliseconds / 1000
        channel.push(handsToPoints(hands), t)
        if muscleChannel:
            muscleChannel.pushNodes(tracker.step(milliseconds / 1000, hands=hands),
                                    muscleChannel.started + milliseconds / 1000)
        index += 1
    capture.release()
    channel.writer.manifest.update({"videoFrames": index, "fps": fps, "video": video.name})
    channel.writer._writeManifest()
    channel.muscles = muscleChannel
    return channel


def main() -> None:
    parser = argparse.ArgumentParser(description="fingers in a camera recording → camera channel")
    parser.add_argument("videos", nargs="+", type=Path)
    parser.add_argument("--model", type=Path, required=True, help="hand_landmarker.task")
    parser.add_argument("--output", type=Path, default=Path("channels"))
    arguments = parser.parse_args()
    detect = mediapipeDetector(arguments.model)
    for video in arguments.videos:
        channel = trackVideo(video, arguments.output, detect)
        manifest = channel.writer.manifest
        print(f"{video.name}: {manifest['videoFrames']} video frames → {manifest['frames']} entropy frames "
              f"({manifest['skippedUnchanged']} unchanged) in {channel.path}")


if __name__ == "__main__":
    main()
