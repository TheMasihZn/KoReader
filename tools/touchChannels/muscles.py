#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""muscles — from points to whole muscles, in the order they contract.

A dot where a finger touched is not enough: this layer says which *muscle*
did it, selects the whole muscle, and keeps the order in which muscles
contracted. It reads what the camera channels give:

  * hands (21 landmarks each)  → joint angles → finger flexors / extensors
  * body pose (33 landmarks)   → elbow, knee, shoulder angles → biceps, triceps, quadriceps…
  * face (52 blendshapes)      → FACS action units → facial muscles

Honest limit: a camera sees movement and expression, not the muscle itself.
For the face this uses FACS, the standard map from expressions to muscles.
For limbs it names the muscle group that moves the joint in that direction;
a muscle tensed without moving (isometric) is invisible here.

Muscle names follow Z-Anatomy / Terminologia Anatomica ("Zygomaticus major
muscle"), so they can select the same muscle in the Blender model.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field

# ---------------------------------------------------------------- geometry
def angle(a, b, c) -> float:
    """Angle at b (degrees) between b→a and b→c. 180 = straight, smaller = bent."""
    v1 = [a[i] - b[i] for i in range(len(b))]
    v2 = [c[i] - b[i] for i in range(len(b))]
    n1, n2 = math.sqrt(sum(x * x for x in v1)), math.sqrt(sum(x * x for x in v2))
    if n1 == 0 or n2 == 0:
        return 180.0
    cosine = max(-1.0, min(1.0, sum(v1[i] * v2[i] for i in range(len(b))) / (n1 * n2)))
    return math.degrees(math.acos(cosine))


# ---------------------------------------------------------------- hands
# MediaPipe hand landmark indices: 0 wrist; thumb 1-4; index 5-8; middle 9-12; ring 13-16; little 17-20
HAND_JOINTS = {
    "thumb":  [(0, 1, 2), (1, 2, 3), (2, 3, 4)],
    "index":  [(0, 5, 6), (5, 6, 7), (6, 7, 8)],
    "middle": [(0, 9, 10), (9, 10, 11), (10, 11, 12)],
    "ring":   [(0, 13, 14), (13, 14, 15), (14, 15, 16)],
    "little": [(0, 17, 18), (17, 18, 19), (18, 19, 20)],
}
HAND_MUSCLES = {   # (bending, straightening)
    "thumb":  ("Flexor pollicis longus muscle", "Extensor pollicis longus muscle"),
    "index":  ("Flexor digitorum superficialis muscle", "Extensor indicis muscle"),
    "middle": ("Flexor digitorum superficialis muscle", "Extensor digitorum muscle"),
    "ring":   ("Flexor digitorum profundus muscle", "Extensor digitorum muscle"),
    "little": ("Flexor digitorum profundus muscle", "Extensor digiti minimi muscle"),
}


def handAngles(landmarks) -> dict[str, float]:
    """Mean bend of each finger's three joints (degrees, 180 = straight)."""
    return {finger: sum(angle(landmarks[a], landmarks[b], landmarks[c]) for a, b, c in joints) / 3
            for finger, joints in HAND_JOINTS.items()}


# ---------------------------------------------------------------- body pose
# MediaPipe pose indices: 11/12 shoulders, 13/14 elbows, 15/16 wrists, 23/24 hips, 25/26 knees, 27/28 ankles
POSE_JOINTS = {
    "left.elbow": (11, 13, 15), "right.elbow": (12, 14, 16),
    "left.knee": (23, 25, 27), "right.knee": (24, 26, 28),
    "left.shoulder": (23, 11, 13), "right.shoulder": (24, 12, 14),
    "left.hip": (11, 23, 25), "right.hip": (12, 24, 26),
}
POSE_MUSCLES = {   # (angle getting smaller, angle getting bigger)
    "elbow": ("Biceps brachii muscle", "Triceps brachii muscle"),
    "knee": ("Biceps femoris muscle", "Quadriceps femoris muscle"),
    "shoulder": ("Latissimus dorsi muscle", "Deltoid muscle"),
    "hip": ("Iliopsoas muscle", "Gluteus maximus muscle"),
}


def poseAngles(landmarks) -> dict[str, float]:
    return {joint: angle(landmarks[a], landmarks[b], landmarks[c]) for joint, (a, b, c) in POSE_JOINTS.items()}


# ---------------------------------------------------------------- face (FACS)
# MediaPipe face blendshape → (FACS action unit, muscle)
FACE_MUSCLES = {
    "browInnerUp":       ("AU1 inner brow raiser", "Frontalis muscle (medial part)"),
    "browOuterUpLeft":   ("AU2 outer brow raiser", "Frontalis muscle (lateral part)"),
    "browOuterUpRight":  ("AU2 outer brow raiser", "Frontalis muscle (lateral part)"),
    "browDownLeft":      ("AU4 brow lowerer", "Corrugator supercilii muscle"),
    "browDownRight":     ("AU4 brow lowerer", "Corrugator supercilii muscle"),
    "eyeWideLeft":       ("AU5 upper lid raiser", "Levator palpebrae superioris muscle"),
    "eyeWideRight":      ("AU5 upper lid raiser", "Levator palpebrae superioris muscle"),
    "cheekSquintLeft":   ("AU6 cheek raiser", "Orbicularis oculi muscle (orbital part)"),
    "cheekSquintRight":  ("AU6 cheek raiser", "Orbicularis oculi muscle (orbital part)"),
    "eyeSquintLeft":     ("AU7 lid tightener", "Orbicularis oculi muscle (palpebral part)"),
    "eyeSquintRight":    ("AU7 lid tightener", "Orbicularis oculi muscle (palpebral part)"),
    "eyeBlinkLeft":      ("AU45 blink", "Orbicularis oculi muscle (palpebral part)"),
    "eyeBlinkRight":     ("AU45 blink", "Orbicularis oculi muscle (palpebral part)"),
    "noseSneerLeft":     ("AU9 nose wrinkler", "Levator labii superioris alaeque nasi muscle"),
    "noseSneerRight":    ("AU9 nose wrinkler", "Levator labii superioris alaeque nasi muscle"),
    "mouthUpperUpLeft":  ("AU10 upper lip raiser", "Levator labii superioris muscle"),
    "mouthUpperUpRight": ("AU10 upper lip raiser", "Levator labii superioris muscle"),
    "mouthSmileLeft":    ("AU12 lip corner puller", "Zygomaticus major muscle"),
    "mouthSmileRight":   ("AU12 lip corner puller", "Zygomaticus major muscle"),
    "mouthDimpleLeft":   ("AU14 dimpler", "Buccinator muscle"),
    "mouthDimpleRight":  ("AU14 dimpler", "Buccinator muscle"),
    "mouthFrownLeft":    ("AU15 lip corner depressor", "Depressor anguli oris muscle"),
    "mouthFrownRight":   ("AU15 lip corner depressor", "Depressor anguli oris muscle"),
    "mouthLowerDownLeft":  ("AU16 lower lip depressor", "Depressor labii inferioris muscle"),
    "mouthLowerDownRight": ("AU16 lower lip depressor", "Depressor labii inferioris muscle"),
    "mouthShrugLower":   ("AU17 chin raiser", "Mentalis muscle"),
    "mouthPucker":       ("AU18 lip pucker", "Orbicularis oris muscle"),
    "mouthStretchLeft":  ("AU20 lip stretcher", "Risorius muscle"),
    "mouthStretchRight": ("AU20 lip stretcher", "Risorius muscle"),
    "mouthPressLeft":    ("AU24 lip presser", "Orbicularis oris muscle"),
    "mouthPressRight":   ("AU24 lip presser", "Orbicularis oris muscle"),
    "jawOpen":           ("AU26 jaw drop", "Digastric muscle"),
    "jawForward":        ("AU29 jaw thrust", "Lateral pterygoid muscle"),
}


def faceMuscles(blendshapes: dict[str, float]) -> dict[str, float]:
    """Activation of each facial muscle (0..1), from MediaPipe blendshape scores.
    Left and right are kept apart: the muscle name gets a side when the shape has one."""
    out: dict[str, float] = {}
    for shape, score in blendshapes.items():
        if shape not in FACE_MUSCLES:
            continue
        _, muscle = FACE_MUSCLES[shape]
        side = "left " if shape.endswith("Left") else "right " if shape.endswith("Right") else ""
        name = side + muscle
        out[name] = max(out.get(name, 0.0), float(score))
    return out


# ---------------------------------------------------------------- tracker
@dataclass
class MuscleTracker:
    """Turns successive frames into whole-muscle activations with their order.

    threshold:      activation above which a muscle counts as contracted
    degreesForFull: how many degrees of joint movement count as a full contraction
    """
    threshold: float = 0.3
    degreesForFull: float = 30.0
    previous: dict = field(default_factory=dict)
    onsets: dict = field(default_factory=dict)        # muscle → t it started contracting
    active: dict = field(default_factory=dict)

    def _fromAngles(self, side: str, angles: dict, table: dict, keyOf) -> dict[str, float]:
        out = {}
        for joint, value in angles.items():
            key = f"{side}{joint}"
            if key in self.previous:
                change = value - self.previous[key]              # negative = bending
                bend, straighten = table[keyOf(joint)]
                muscle = bend if change < 0 else straighten
                prefix = joint.split(".")[0] + " " if "." in joint else side.replace(".", " ")
                name = (prefix + muscle).strip()
                out[name] = max(out.get(name, 0.0), min(1.0, abs(change) / self.degreesForFull))
            self.previous[key] = value
        return out

    def step(self, t: float, hands=(), pose=None, blendshapes=None) -> dict:
        """One frame. hands: [{"side": "left", "landmarks": [...21]}]; pose: 33 landmarks;
        blendshapes: {name: score}. Returns {muscle: {activation, onset, order}}."""
        levels: dict[str, float] = {}
        for hand in hands:
            levels.update(self._fromAngles(hand["side"] + ".", handAngles(hand["landmarks"]),
                                           HAND_MUSCLES, lambda finger: finger))
        if pose is not None:
            levels.update(self._fromAngles("", poseAngles(pose), POSE_MUSCLES, lambda j: j.split(".")[1]))
        if blendshapes:
            levels.update(faceMuscles(blendshapes))

        self.active = {name: level for name, level in levels.items() if level >= self.threshold}
        for name in self.active:
            self.onsets.setdefault(name, t)
        for name in list(self.onsets):
            if name not in self.active:
                del self.onsets[name]                          # relaxed: next contraction is a new onset
        order = sorted(self.onsets, key=lambda name: (self.onsets[name], name))
        return {name: {"activation": round(self.active[name], 3), "onset": round(self.onsets[name], 3),
                       "order": order.index(name) + 1} for name in order}
