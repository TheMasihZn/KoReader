# The active directory drives the UI

- **Standard:** The cursor frame says where we are: the path and the active directory (his concept: the alley we are in now). When it changes, that folder is loaded and the UI goes there by itself.
- **Applies to:** The OS's LLM and the file browser.
- **Function (input → output):** frame:go('Apps.Notes') → the file browser shows /sdcard/Q/Apps/Notes
- **Check / run:** `texlua tools/corridor/cursorframe_test.lua` → tests pass
- **Set in:** this chat, voice, 2026-12-19
