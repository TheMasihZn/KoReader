# Handoff: who does what (2026-12-15)

Base branch for everything: `claude/pulldown` (it already contains every other branch of this repo except
`launcher/onePackage`, `claude/releases` and `kos-update`). Rule: LLMs commit on their own branch
(`claude/…`, `gemini/…`, `antigravity/…`); Masih pushes by hand. Errors go to the Error inbox.

## Done by Claude (branch `claude/servicesInbox`, on top of `claude/pulldown`)

- `frontend/apps/kos/services.lua`: every service is a switch (`kos_service_<id>`). Built-in: mic, llm,
  colab_server, error_capture, wireless_debug. Other plugins add theirs with `Services.register{...}`.
- Quick settings shows one tile per service (`QuickTiles.catalog`).
- Gated: voice pills (mic), ALM ask + Colab AI send (llm), Colab micro-app server start/stop (colab_server).
- Wireless debugging tile: `settings put global adb_wifi_enabled`; if Android refuses, the tile explains the
  one-time grant and the refusal goes to the Error inbox.
- `frontend/apps/kos/errorinbox.lua` + `plugins/errorinbox.koplugin`: append-only `Q/errors/inbox.jsonl`;
  catches Lua errors in `UIManager:sendEvent/broadcastEvent` and app start-up; reads in crash.log (new part)
  and files in `Q/errors/shared/`; "Give me the errors" = one prompt on the clipboard, then a delivered marker.
- Tests: `luajit tools/corridor/errorinbox_test.lua` (all pass); `tools/corridor/test.lua` still 239/0.
- `doc/statelessOs.md`, `INDEX.md` (+ `tools/corridor/make_index.py`), this file.

## For Antigravity (has the laptop, Android build and the phones)

1. Android share receiver in the launcher (`launcher/onePackage`): intent-filters for `ACTION_SEND` and
   `ACTION_SEND_MULTIPLE` (`text/*`, `image/*`, `*/*`). Write each share as a file into
   `<storage>/Q/errors/shared/` (text → `.txt`, streams copied with their name, prefix with a timestamp),
   then open KOReader. The Lua side already reads that folder on start and resume.
2. Declare `android.permission.WRITE_SECURE_SETTINGS` in the launcher manifest (needed before
   `pm grant` can work for the wireless-debugging tile).
3. Shizuku inside the one APK: fork RikkaApps/Shizuku (Apache 2.0). Its license forbids the name "Shizuku",
   its launcher icon, the app id `moe.shizuku.privileged.api` and the `moe.shizuku.manager.permission.*`
   permissions: rename all of them. Goal: on-device wireless pairing, then grant our own permissions
   (WRITE_SECURE_SETTINGS) and run shell-level commands from Lua.
4. One folder on storage: move `/sdcard/koreader`, `/sdcard/koreadersecondinstance` and other top-level
   folders under `/sdcard/Q/apps/<app>/`, with a one-time migration; nothing else in the storage root.
5. Build the APK, install on the Fold and S23 FE, and check on device: tap every search result in Overview
   (Colab AI row included), every tile, every service switch. Every failure ends up in the Error inbox.
6. Bring `launcher/onePackage`, `claude/releases`, `kos-update` into the one branch (the launcher as a
   folder, since its history is separate), then run `python3 tools/corridor/make_index.py`.

## For Gemini (chats, Drive, theory)

1. Collect from its chats everything that was asked for the OS but is not in `doc/osItems.md` or
   `doc/handoff.md`; one line each, with the date and Masih's words. Put the list in the Drive archive.
2. Do not rebuild anything that is listed as built here.

## Open (Masih decides)

- Default of the microphone switch: on (as now) or off until switched on.
- The exact cause of "search results cannot be tapped": wait for the Error inbox to catch it on the device.
