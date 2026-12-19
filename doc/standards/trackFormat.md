# One track format for everything physical

- **Standard:** Any number of channels, one format: fingers on screens, joints and their angles, muscles in the order they contract, contact points with 3D space; surface2d or world3d; the gaze channel is shared through Q.
- **Applies to:** Touch, camera, gaze, muscle channels; future glasses.
- **Function (input → output):** fingers.fold50.<start>.record with manifest space=surface2d
- **Check / run:** `python3 -m unittest discover -s tools/touchChannels` → tests pass (12)
- **Set in:** doc/touchChannels.md; this chat, voice, 2026-12-19
