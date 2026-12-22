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

## Principles of the shell (from Masih, 2026-12-09)

1. **Nothing hidden.** An app instance is either on screen (a pane, updating or waiting for an
   update) or stopped. There is no task-switcher button because there are no hidden tasks; nothing
   lurks in the background. Corridor code stops its timers when KOReader leaves the screen.
2. **Everything reports.** Every app says what it holds and does (Q `presence.json`, the visualizer's
   event log). What is not reported does not exist for the system.
3. **Access is granted by the user**, per app, through the OS's own grants (Android permissions,
   accessibility, All files access). Corridor never grants itself anything.
4. **With Android, not against it.** KOReader keeps only the keys it uses at that moment; Back walks
   KOReader's own stack and then returns to where you came from (see `keygate.lua`).
5. **LaTeX is rendered wherever text is shown**, and a pane can hold any app: a book, a terminal, a
   web page, a Linux program (roadmap below).
6. **No UI element is hidden under another** (rule, 2026-12-10). Nothing is drawn on top of
   something else: dialogs, menus, keyboards, notifications and rendered math take their own space
   (a pane, a strip, a line), and what was there moves or shrinks instead of being covered. A thing
   that cannot get its own space waits until it can.
7. **Nothing we build is invisible** (2026-12-17). Every action an app or plugin of ours adds is
   listed in *What we built* (`whatsbuilt.koplugin`, data from `apps/kos/shortcuts.lua`): tap runs it,
   hold says which gestures run it. Things that run by themselves (dock, corner long-press -> ALM,
   settings in Q, ...) are listed there too, with their switch.
8. **Settings are Q** (2026-12-17). Every setting change is journaled to Q and reaches every other Q,
   setting by setting, newest change wins; device-only values stay on the device (`apps/kos/qsettings.lua`).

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
   ├─ KOReader inside UniOS (data /sdcard/koreader, KOReader's own default folder)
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
    sessions/<settingsId>/settings_applied.lua  which setting changes this Q already has (per instance)
    settings/<settingsId>.qset         append-only settings journal, one line per change:
                                       t (ms, hybrid clock) \t seq \t instance \t file \t key \t set|del \t value (one-line Lua)
    bin/q-sync.sh, bin/q-sync.ps1      transport, copied out of the APK by the Q plugin
```

`instanceId` = `<device model>-<data folder name>` (characters outside `[A-Za-z0-9._-]` become `_`).
Files ending in `.qpart` are half-written by a transport and never listed.
`settingsId` = `<device model>-<data folder name>-<random tag>`: the tag lives in KOReader's install folder
(outside Q), so two phones of the same model stay apart. Settings files (`apps/*/settings.reader.lua`,
`apps/*/settings/**`) are not copied whole by the transport; they travel only through the journals.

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
- **One KOReader, one data folder** (`datastorage.lua`, `koreaderunify.lua`): on Android the data folder is always
  `/sdcard/koreader`, whatever the app is called. The folders of the former second instances
  (`Q/apps/koreadersecondinstance`, `koreadersecondinstance`, `Q/apps/koreader`) are read once: what the main
  folder lacks is copied in, its own settings win, and the old folders are never moved or deleted.
- **Pure-Lua cores with injected I/O** (`optimizer.lua`, `qtree.lua`): the same file runs in KOReader,
  desktop Lua and Termux, and is tested without a device.
- **Key gate on the NDK boundary** (`frontend/device/android/keygate.lua`): stock KOReader consumed
  every hardware key, so volume, media and keyboard shortcuts never reached Android. The gate wraps
  `AInputQueue_preDispatchEvent` and finishes unused keys as *not handled*. KOReader keeps Back,
  volume only while a book is open, and keys its event map names; Meta+anything goes to Android.
  A key's first press decides for its repeats and its release. No base file is copied.
- **Back = where you came from** (`back_to_exit = "leave"`, the Android default): dialogs, link
  history, then the file browser if the book was opened there; at the bottom KOReader closes for real
  and Android shows the app it came from. Not `moveTaskToBack`: that would park KOReader hidden.

- **Dock for the keyboard** (`frontend/ui/dock.lua`, principle 6): KOReader drew its keyboard and
  input dialog over the book or file list. Now the screen's viewport shrinks to the area above them,
  everything else is told the new size (the events of a window resize) and lays out again, and the
  keyboard and its dialog paint into their own strips at the bottom of the full buffer. Closing the
  keyboard gives the space back. On Android, non-e-ink, upright; `dock_keyboard = false` turns it off.
  Still open under principle 6: other dialogs, menus and notifications are drawn over the screen;
  they belong in panes (kos workspace) or strips the same way.

## UX examples and user flows

| You do | Corridor does |
|---|---|
| Open a PDF from Files or Gmail | KOReader opens it. Back walks the book's link history, then closes KOReader: you are in Files/Gmail again. |
| Open a book from KOReader's file browser | Back from the book returns to the file browser; Back there closes KOReader. |
| Press volume in the file browser | Android's volume panel (KOReader does not use the key there). |
| Press volume while reading | Page turn (unless Settings > Volume keys is off; then Android's volume). |
| Meta+Tab, Alt+Tab, Meta+arrows on a keyboard or in DeX | Android's window switching; KOReader never sees them. |
| Arrow keys, Enter, letters on a keyboard | KOReader navigation and typing, as its event map says. |
| Tap a search field | The keyboard and the search box take the bottom of the screen; the book or file list moves up into the space left, nothing covered. Close the keyboard: full size again. |
| Unfold the Fold / connect DeX | KOReader resizes (`ScreenResize`); the tiling home re-tiles 1 → 2 → 4 panes. |
| Save an optimizer layout or a LaTeX line | It lands in Q; every device sees it after the next sync; the Q menu shows it as *partial*, then *entangled*. |
| Swipe KOReader away | It is gone, nothing keeps running; next start republishes its presence. |

## Roadmap (asked for; what is possible on a stock, unrooted Fold 5)

- **LaTeX on every screen.** Android does not let an app redraw another app's text. Possible without
  root: an accessibility service (the visualizer already has the permission model) reads the text and
  its bounds from every window and finds `$…$`/`\(…\)`/`\command`. Because nothing may cover
  anything (principle 6), the rendered math is not drawn over the app: it appears in its own pane
  or strip next to the app (the app's window gives up that space), line by line, in reading order.
  Rendering: JLaTeXMath (offline, Java) or KaTeX in a WebView.
  Text inside images/canvases needs screen capture + OCR (MediaProjection; the user approves each
  session). Inside KOReader: every non-editable text through `latexsym.compile` (corridorhome option).
- **A pane can hold any app ("containers").** Android apps: Android itself is the container; the
  tiling home launches them into bounds (freeform/DeX `ActivityOptions.setLaunchBounds`), so the OS
  window manager tiles real apps. Linux programs: proot in Termux or the `:ide` process of the
  one-package APK, shown through Termux:X11 (already on the Fold). Docker needs kernel features the
  stock Samsung kernel does not offer to apps; a VM needs the Android Virtualization Framework,
  which this phone is not known to expose. Neither is needed for the above.
- **DeX and wide screens.** KOReader already resizes; the launcher manifest needs
  `resizeableActivity`, DeX keep-alive meta-data and no forced orientation (launcher repo, q-09).
- **Web viewer.** A WebView pane for `.html` files and small web apps from Q (offline, no file:// access
  outside Q, JavaScript on). Needs the launcher (Java) side: a second activity started by KOReader
  with the file path; KOReader's file browser routes `.html`/`.htm` to it.

## Self-similar structure

Every level of KOReader OS shares one recursive container-and-zoom shape:

```
OS  →  workspace split  →  pane  →  app  →  formula system  →  formula  →  subexpression
```

- **Workspace splits (`frontend/apps/kos/workspace.lua`)**: a recursive binary split tree; every node is either a split of two subtrees or a leaf pane.
- **Apps (`frontend/apps/kos/appwindow.lua`)**: every app renders inside the same `AppWindow` frame, whether fullscreen or inside a workspace pane.
- **Formula systems (`frontend/apps/kos/mathc.lua`, `plugins/formulas.koplugin`)**: a `.formulas` document holds sections; each section is a DAG of definitions; tapping any derived output calls `Mathc.subsystem(sys, name)` and opens the **exact same page** on that variable's dependency subgraph, zooming down until you reach leaf inputs and constants.

**Honest labelling:**
- The idea that *"the universe is fractal"* is labelled **[MASIH HYPOTHESIS]**.
- Using a single self-similar UI/data structure across OS panes and formula subsystems is an **engineering choice**: one generic compiler and one window type replace writing a separate plugin per simulation.
- **Physics & knowledge cutoff**: built-in constants (`k_B`, `h`, `c`, `e`, `N_A` SI-2019 exact; `G` CODATA measured; `π`) are labelled **[KNOWN PHYSICS]**, while example numbers are labelled **[GUESS]**. Physics findings published after the model's knowledge cutoff cannot be verified automatically; add new findings as honestly labelled lines in any `.formulas` file. Computing a formula evaluates what the formula says and keeps its labels—it never proves a hypothesis.

## Open (not built yet)

- Pasting into Termux from the phone (accessibility service in the visualizer, or Termux `RUN_COMMAND`).
- Kindle build of the corridor; the io-decision-layer simulator; the sharedSpace handshake (ack, settings equalization).
- Q tombstones (the forget protocol P7): today a deletion is undone by the next sync from another device.
