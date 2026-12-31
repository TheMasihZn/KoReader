#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""gazeTrack — the camera → where the eyes look → the shared gaze channel in Q.

    pip install mediapipe opencv-python
    python gazeTrack.py --model face_landmarker.task --calibration gazeMap.json [--camera 0 | video.mp4]

One MediaPipe face landmarker gives, per frame, the iris points (gaze) and 52
blendshapes (face muscles, see muscles.py). The iris position inside each eye's
corners becomes the eye feature; the calibration map (gazeCalibration.py, fitted
from taps, see touchChannels.tapsWithGaze) turns it into a point on the screen;
the point goes into the gaze channel, shared to every device through Q, and the
blendshapes go into an overlapping muscle channel.

Model (downloaded once on the laptop):
https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gazeCalibration import GazeCalibration  # noqa: E402
from muscles import MuscleTracker  # noqa: E402
from touchChannels import ChannelHub, Point  # noqa: E402

# MediaPipe face mesh indices: eye corners and iris centres
LEFT = {"outer": 33, "inner": 133, "top": 159, "bottom": 145, "iris": 468}
RIGHT = {"outer": 263, "inner": 362, "top": 386, "bottom": 374, "iris": 473}


def eyeFeature(landmarks, eye) -> tuple[float, float] | None:
    """Iris position inside the eye: (0,0) outer-top corner … (1,1) inner-bottom."""
    try:
        o, i, t, b, c = (landmarks[eye[k]] for k in ("outer", "inner", "top", "bottom", "iris"))
    except (IndexError, KeyError):
        return None
    width, height = i[0] - o[0], b[1] - t[1]
    if abs(width) < 1e-6 or abs(height) < 1e-6:
        return None                                    # eye closed or not visible
    return ((c[0] - o[0]) / width, (c[1] - t[1]) / height)


def headPose(landmarks) -> tuple[float, float, float]:
    """Rough yaw, pitch and distance from the face mesh (nose tip 1, eye corners)."""
    nose, l, r = landmarks[1], landmarks[33], landmarks[263]
    eyeDistance = max(1e-6, abs(r[0] - l[0]))
    yaw = (nose[0] - (l[0] + r[0]) / 2) / eyeDistance
    pitch = (nose[1] - (l[1] + r[1]) / 2) / eyeDistance
    return (yaw, pitch, 1.0 / eyeDistance)


def step(face, calibration: GazeCalibration | None, gaze, muscleChannel, tracker: MuscleTracker, t: float):
    """One frame. face = {"landmarks": [(x, y, z)…478], "blendshapes": {name: score}} or None."""
    if face is None:
        return gaze.push([], t) if gaze else False                  # no eyes: outside the tracked zone
    lm = face["landmarks"]
    left, right, head = eyeFeature(lm, LEFT), eyeFeature(lm, RIGHT), headPose(lm)
    if gaze:
        points = []
        guess = calibration.predict(left, right, head) if calibration else None
        if guess:
            w, h = calibration.screen
            points.append(Point("gaze", guess["x"] / w, guess["y"] / h, {"map": guess["map"]}))
        if left:
            points.append(Point("leftEye", *left))
        if right:
            points.append(Point("rightEye", *right))
        gaze.push(points, t)
    if muscleChannel is not None:
        muscleChannel.pushNodes(tracker.step(t, blendshapes=face.get("blendshapes")), t)


def main():
    import cv2
    import mediapipe as mp
    from mediapipe.tasks.python import BaseOptions
    from mediapipe.tasks.python.vision import FaceLandmarker, FaceLandmarkerOptions, RunningMode

    parser = argparse.ArgumentParser(description="camera → gaze channel (Q) + muscle channel")
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--calibration", type=Path, help="gaze map JSON (gazeCalibration.save)")
    parser.add_argument("--source", default="0", help="camera index or a video file")
    parser.add_argument("--screen", default="screen")
    args = parser.parse_args()

    landmarker = FaceLandmarker.create_from_options(FaceLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=str(args.model)), running_mode=RunningMode.VIDEO,
        output_face_blendshapes=True, num_faces=1))
    calibration = GazeCalibration.load(args.calibration) if args.calibration else None
    hub = ChannelHub(Path("channels").resolve())
    gaze = hub.open("gaze", "gaze", args.screen)
    muscleChannel = hub.open("faceMuscles", "muscle", args.screen)
    tracker = MuscleTracker()
    capture = cv2.VideoCapture(int(args.source) if args.source.isdigit() else args.source)
    fps = capture.get(cv2.CAP_PROP_FPS) or 30.0
    index = 0
    while True:
        ok, frame = capture.read()
        if not ok:
            break
        ms = int(index * 1000 / fps)
        result = landmarker.detect_for_video(mp.Image(image_format=mp.ImageFormat.SRGB,
                                                      data=cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)), ms)
        face = None
        if result.face_landmarks:
            face = {"landmarks": [(p.x, p.y, p.z) for p in result.face_landmarks[0]],
                    "blendshapes": {c.category_name: c.score for c in (result.face_blendshapes or [[]])[0]}}
        step(face, calibration, gaze, muscleChannel, tracker, gaze.started + ms / 1000)
        index += 1


if __name__ == "__main__":
    main()
