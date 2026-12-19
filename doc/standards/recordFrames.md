# Everything is saved as .record entropy frames

- **Standard:** One format for saving: .record; a frame is written only when information changes: Φ_n = Φ_(n−1) + 𝛛(Φ_n); chats are saved inside it too; state, not pixels.
- **Applies to:** Recordings, channels (touch, gaze, muscle), chats.
- **Function (input → output):** a still screen for ten minutes = one frame
- **Check / run:** `python3 tools/touchChannels/record.py frame "{path}" {n}` → Φ_n as JSON
- **Set in:** memory /areas/framal-entropy.md, /areas/screencam.md; https://claude.ai/chat/0b4a6561-6fb5-4c6f-a7f7-8ae394f165cb (2026-11-27)
