# Touch channels: fingers, gaze and muscles as entropy frames

Stated by Masih on 2026-12-19. Labels: [MASIH] his rule or definition, [KNOWN] established, [GUESS] not measured yet.
Notation: 𝛛_t(X) = the difference of X over t; Φ_n = Φ_(n−1) + 𝛛(Φ_n).

Code: `tools/touchChannels/` (Python, runs in Termux or on the laptop). Tests: `python3 -m unittest discover -s tools/touchChannels`.

## Rules

1. [MASIH] Track the fingers in every camera recording, and use the same algorithm for many things in UniOS.
2. [MASIH] A device may open **as many touch channels as it wants**, and channels **may overlap**: the same finger
   can belong to several channels at once.
3. [MASIH] **One channel is shared between devices through the shared folder Q. That channel is Gaze Screen's**:
   every device knows where the eyes are, on any screen.
4. [MASIH] Not only fingers: **body position and the angles between body parts**, and **the muscles that contract**,
   on the face too. A dot where a finger touched is not enough: say *this muscle exists, this muscle contracted*,
   **select the whole muscle**, and select the muscles **in the order they contract**.
5. [MASIH] **n channels, one format.** It must track any number of channels with **one single format: the track
   format**, for everything physical of his and every physical controller: a finger's position on a screen, the
   joints' positions and angles, and the points where the body touches 3D space.

## The track format

[MASIH] One format for every tracked thing. Here it is a `.record` (entropy frames) whose `manifest.json` says:

| Field | Meaning |
|---|---|
| `channel`, `kind` | name; `touch`, `camera`, `gaze` or `muscle` |
| `surface` | what the coordinates belong to: a screen, a camera image (`glasses.worldCamera`), a room, a body |
| `space` | `surface2d`: x, y in 0…1 of the surface · `world3d`: x, y, z in metres in the world |
| `camera` | which camera saw it, when it is not the surface's own (`glasses.eye`) |
| `device`, `startedEpoch` | who wrote it and when, so devices merge by time |

Each point is `{x, y[, z], …}` under a stable name (`right.index.tip`, `left.elbow`, `right.palm`); a muscle is a
named node `{activation, onset, order}`. A frame is written only when something changed.

## How it is built

| Part | What it does | Rule |
|---|---|---|
| `touchChannels.py` | `ChannelHub.open(name, kind, surface, accepts)`; kinds `touch`, `camera`, `gaze`, `muscle`. Every channel is a `.record` (entropy frames: one is written only when a point moved, appeared or vanished, below 1/10000 of the surface is not news). | 1, 2 |
| shared gaze channel | Gaze channels live in `Q/channels/`. Each device writes **only its own file** (`gaze.<device>.<start>.record`), so the shared folder never has two writers on one file; `mergeShared` reads all devices' files as one timeline, `stateAt` gives each device's latest gaze. | 3 |
| `handTrack.py` | Any video → MediaPipe hand landmarker (21 named points per hand: `right.index.tip` …) → a `camera` channel, plus an overlapping `muscle` channel. | 1, 4 |
| `muscles.py` | Joint angles (hands, body pose) and face blendshapes → whole muscles with activation 0…1, onset time and **order of contraction**. Names follow Z-Anatomy, so the same muscle can be selected in the Blender model (see the muscle-mapping project). | 4 |
| `tapsWithGaze` | Every finger landing on a screen becomes a calibration pair for Gaze Screen (the eyes were on that spot), joined with the gaze channel of the same device. | 3 |
| `entropyBits` | Conservative entropy credit of finger movement, the same rule as procRandom: fingers as a randomness source. | 1 |

## Gaze: what to install

- **Laptop (now):** `pip install mediapipe opencv-python`, the model `face_landmarker.task` (once, from Google), then
  `python3 tools/touchChannels/gazeTrack.py --model face_landmarker.task --calibration gazeMap.json`. One model gives
  the iris (gaze) and 52 blendshapes (face muscles); gaze goes to the shared gaze channel in Q, muscles to a muscle
  channel. The calibration map is `tools/touchChannels/gazeCalibration.py`, fitted from taps (`tapsWithGaze`).
- **Phone, inside UniOS (next):** MediaPipe Tasks for Android (`com.google.mediapipe:tasks-vision`) in the UniOS APK
  as a camera service writing the same gaze channel. Not built yet.

## Uses in UniOS (the same algorithm, many places)

- **Gaze Screen:** taps refine the gaze map on every device (`tapsWithGaze` → calibration map with interpolation).
- **Input:** channels are input layers; a gesture is a pattern on a channel, not a fixed touch event.
- **Randomness:** finger and eye movement as an entropy source (Entropy Dice, procRandom).
- **`.record` replay:** a screen recording carries the fingers that drove it, so a replay shows what was touched.
- **Muscle mapping:** the muscle channel is the training data for one neural network per muscle.
- **Stateless OS:** touch, camera and gaze are outside inputs, so by rule 3 of `statelessOs.md` they are part of
  the seed and are always written, append-only.

## Future plan: glasses (camera independent of the screen)

[MASIH] 2026-12-19, written down as a future plan: 3D glasses with **one camera looking at the eye** and **one
camera looking at the world**, so the gaze is mapped onto the image of the world, not onto a screen. The camera no
longer has to sit on the display. The records made now must already be able to carry this.

- **Already supported by the track format:** a gaze channel whose `surface` is the world camera
  (`glasses.worldCamera`) and whose `camera` is the eye camera (`glasses.eye`), with `z` = distance to what is
  looked at; the same channel shared through Q like every gaze channel. Tested in `GlassesTests`.
- **The mapping is the same algorithm:** eye-camera features → point on the world-camera image, a calibration map
  with interpolation (as on the phone), calibrated by looking at points the world camera can see.
- [KNOWN] **Glue, don't rebuild:** Pupil Labs Core is an open-source head-mounted eye tracker (eye camera + world
  camera, software on GitHub as `pupil-labs/pupil`); its hardware and gaze mapping are the reference to start from.
- **Later:** with the world camera, every channel can move from `surface2d` to `world3d`: where in the room the eyes
  and fingers are, and the body's contact points with 3D space.

## Honest limits

- [KNOWN] A camera sees movement and expression, not the muscle itself. The face uses FACS (the standard map from
  expressions to muscles). For limbs the layer names the muscle group that moves the joint in that direction; a
  muscle tensed without moving (isometric) is invisible.
- [KNOWN] MediaPipe's models (`hand_landmarker.task`, `pose_landmarker.task`, `face_landmarker.task`) are
  downloaded once from Google on the laptop or by GitHub Actions. The sandbox that wrote this could not reach
  Google, so `handTrack.py` is tested with a stand-in detector, not the real model.
- [GUESS] Q's default path on Android is `/sdcard/Q` (from `q.koplugin`); the Python tools read it from `UNIOS_Q`.

## Paste to install (same session)

[MASIH] Every web app Claude makes must be readable and installable by pasting: paste Claude's reply into UniOS
and the app arrives in its menu. **App installer → Paste an app.** Every fenced block whose first line is
`unios-file: <app>/<file>` (in the comment style of that language) is installed:
`name.koplugin/…` as a KOReader app (after a restart), anything else as a web micro-app in `Q/microapps/<app>/`,
shared to every device and opened through the local micro-app server (`http://127.0.0.1:8790/<app>/`).
Three ways in, all the same installer: **App installer → Paste an app**, **App installer → Install from the
clipboard**, or the **Overview search bar**: paste the reply there (or type "paste" and pick **Paste app: install
from the clipboard**) and the first result is **Install the apps in this paste**. Text without a marked file goes
to the search bar's usual **Ask AI** row. Nothing is run while installing. Code: `frontend/apps/kos/pasteinstall.lua`, tests `tools/corridor/pasteinstall_test.lua`.
First web app in this format: `doc/microapps/entropyDice/index.html`.
