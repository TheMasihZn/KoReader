# Corridor architecture

Corridor is the KOReader fork `TheMasihZn/KoReader` (branch `corridor`) used as the shell of an
"operating system of LLMs": every device runs the same reader, and all devices share one tree, **Q**.
This file is the map. `corridor.prompt` (next to it) is the seed: enough to regenerate the system.

## One rule

**State(n) = State(n − 1) + delta.** Nothing is overwritten in place, nothing is deleted by the
system. The same rule shows up at every level:

| Level | Base | Delta |
|---|---|---|
| Snapshots (Drive archive) | `0027.snapshot` | `0028.snapshot` (`follows`, `vectorClock`) |
| APK | CI build of the fork (native libs + `koreader.7z`) | `zz-corridor-overlay.7z` (Lua changes) |
| Version | base `version.txt` | `-corridor-<fingerprint of the delta>` |
| Q tree | what a device holds | what the transport brings; conflicts keep both copies |

## Components

```
                 Google Drive  gdrive:Q
                       ▲   (rclone bisync, every 15 min; one Google sign-in, token refresh after)
      ┌────────────────┼──────────────────────────┐
      │                │                          │
  Phone (Fold 5)    Phone 2                    PC (Windows)
  /sdcard/Q         /sdcard/Q                  %USERPROFILE%\Q
   │  Termux job     │                          scheduled task "Q sync"
   │                 │
   ├─ KOReader secondInstance (org.koreader.launcher.fdroid, data /sdcard/koreadersecondinstance)
   │    plugins/q.koplugin              publish manifest + presence, entanglement view, seeds Q/.q/bin
   │    plugins/keyboardlayout.koplugin layout optimizer, results to Q/keyboard/
   │    plugins/terminal, SSH, alm …    from secondInstance
   ├─ inputOutputVisualizer (com.theMasihZn.inputOutputVisualizer)
   │    accessibility + notification listener → append-only events.jsonl, timeline map
   └─ Q Android app (IntellijCommunityAndroid :app, other session) — LAN peer sync of the same Q
```

## Q on disk

```
Q/
  …user files…                         anything; synced as is
  keyboard/<time>.layout.txt           optimizer reports
  .q/                                  metadata, synced like everything else
    sessions/<instanceId>/manifest.tsv md5 \t size \t mtime \t path   (sorted, '#' header)
    sessions/<instanceId>/presence.json instanceId, device, app, version, fingerprint, files, bytes, lastSeenDay
    bin/q-sync.sh, bin/q-sync.ps1      transport, copied out of the APK by the Q plugin
```

`instanceId` = `<device model>-<data folder name>` (characters outside `[A-Za-z0-9._-]` become `_`).
Files ending in `.qpart` are half-written by a transport and never listed.

**Entanglement** of a path across all instances that published a manifest:

- *entangled*: present on every instance with the same md5 (mtime ignored)
- *diverged*: present on every instance, md5 differs somewhere
- *partial*: missing on at least one instance

Entanglement ratio = entangled paths / all paths (1 for an empty Q).

## Build and install

| What | Where | Command |
|---|---|---|
| Lua plugins + tests | `D:\koreader-corridor` | `lua tools/corridor/test.lua` |
| KOReader APK | `IntellijCommunityAndroid\koreader` | `.\gradlew.bat -p koreader corridorInstall` |
| KOReader log | same | `.\gradlew.bat -p koreader corridorLog` |
| Visualizer | `IntellijCommunityAndroid\visualizer` | Run ▶ in Android Studio, or `.\gradlew.bat :visualizer:installDebug` |
| Native KOReader core | GitHub Actions of the fork | push to `secondInstance` → release `corridor-*` |

The native core (LuaJIT, MuPDF, crengine …) only builds on Linux with the NDK, so local builds reuse
the CI APK as base and add the Lua delta. A new base is needed only when native code changes.

## Decisions and their reasons

- **Transport is rclone + Google Drive**, not KOReader's cloud plugin: it works the same on Termux,
  Windows and Linux, keeps the OAuth refresh token (sign in once), and `bisync` keeps conflict losers
  as numbered copies, which matches append-only.
- **Q plugin observes, it does not copy.** Moving bytes is the transport's job; the plugin proves
  sameness (manifests) so any transport — Drive, LAN app, USB — can be checked the same way.
- **Overlay archive instead of rewriting `koreader.7z`**: the base stays byte-identical to CI, the
  delta is small, and its fingerprint is the version, so the launcher re-extracts exactly when needed.
- **Pure-Lua cores with injected I/O** (`optimizer.lua`, `qtree.lua`): the same file runs in KOReader,
  desktop Lua and Termux, and is tested without a device.

## Open (not built yet)

- Pasting into Termux from the phone (accessibility service in the visualizer, or Termux `RUN_COMMAND`).
- Kindle build of the corridor; the io-decision-layer simulator; the sharedSpace handshake (ack, settings equalization).
- Q tombstones (the forget protocol P7): today a deletion is undone by the next sync from another device.
