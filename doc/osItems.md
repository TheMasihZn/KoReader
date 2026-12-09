# Items for the OS, with where each came from

Tag: **you** = the user asked for it. **me** = I added it. **?** = I am not sure what is meant; question below.
Status: built, declared (written in `osEmbedding.md`, not built), or open.

| # | Item | From | Status |
| --- | --- | --- | --- |
| 1 | Fix home folder crashes | you | built |
| 2 | Debounced window resize (notification panel crash) | me | built, unconfirmed on device |
| 3 | Logcat app | you | built |
| 4 | Input layer: tap, hold, swipe, type, key, listen | you | built |
| 5 | Overlay ring and trace log for the input layer | me | built |
| 6 | Volume keys go to Android by default | you | built |
| 7 | Thumbnails and Preview | you | built |
| 8 | Thumbnail cache cap (100 MB default) | me | built |
| 9 | Share app and laptop shared folder | you | built |
| 10 | PIN on the laptop bridge | me | built |
| 11 | Home as landing screen | you | built |
| 12 | Menu look settings (lines, corners) | you | built |
| 13 | App debugger with crash trail | you | built |
| 14 | Layout bounds overlay | you | built |
| 15 | Switch off an app after repeated crashes | me | built |
| 16 | Movable Home icons, One UI style order | you | built |
| 17 | Home layout settings | you | built |
| 18 | Common "needs / under development" notice | you | built |
| 19 | Nothing enters the common library without your say | you | rule |
| 20 | LaTeX art library | you | built |
| 21 | Physics library | you | built |
| 22 | Simulation window | you | built |
| 23 | Pendulums app (2, 3, n) | you | built |
| 24 | Light lab: single and double slit | you | built |
| 25 | Shannon entropy per frame in Light lab | me | built |
| 26 | Aspect ratio per app window | you | built |
| 27 | Generated files flagged in git | you | built |
| 28 | Release package | you | built |
| 29 | Versioned releases and CI | you | built, not pushed |
| 30 | camelCase names, no hyphens | you | built |
| 31 | 3D animation of the layered Lua idea | you | open, meaning unclear |
| 32 | Hand files to IntelliJ or Android Studio | you | declared |
| 33 | Bottom reading menu redesign | you | open |
| 34 | Home canvas replaces Recents | you | built as Canvas app (pan, notes, apps; depth stored, not drawn); not yet the Home |
| 35 | Drag and drop for Home icons | you | open |
| 36 | Telegram-style Claude app | you | open, needs API key or laptop choice |
| 37 | Dotted file versions | you | built (versions app, dotted copies, change log); UI beyond the app open |
| 38 | GitHub backup per space | you | open |
| 39 | Webcam and audio-video pipeline | you | open |
| 40 | System keyboard | you | open, needs fork of the launcher |
| 41 | Local model through the input layer | you | open |
| 42 | Developer suite like IntelliJ's welcome screen | you | open |
| 43 | Software GPU that fools every program | you | declared |
| 44 | Mesa llvmpipe, lavapipe, SwiftShader as the means | me | declared |
| 45 | Emulate any device | you | declared |
| 46 | One virtual-device daemon or one driver per class | me | question for OS chat |
| 47 | Pre-AI text corpus | you | declared |
| 48 | Runner contract with providers per platform | me | declared |
| 49 | Remove Termux | you | declared |
| 50 | Windowed terminal | you | declared |
| 51 | Windows 11 title buttons | you | built (0.2.0), not tested on device |
| 52 | Endless page, left, right, up, down | you | declared |
| 53 | Five-finger pull for depth | you | declared, may be blocked by Android |
| 54 | Lua engine on the lightest AOSP kernel | you | declared |
| 55 | Java on demand, embedded or shared | you | declared |
| 56 | E-ink friendly One UI look, black and white default | you | declared |
| 57 | Accessible colour version fitted to each display | you | declared |
| 58 | Only an `apps` page in the repository | you | declared |
| 59 | A named app comes as itself or a recompiled free alternative | you | declared |
| 60 | Transparency settings per app | ? | question 1 |
| 61 | Remove temporal, spatial, energetical boilerplate | you | declared |
| 62 | Settings grouped by time, space, energy; classic out of sight | you | built (Settings app); classic menu reachable from its bottom button |
| 63 | Settings tree derived from entropy | you | built (entropy order, tested); uses the stand-in, not Framal Entropy |
| 64 | Simulation to feed cases into the tree | you | declared |
| 65 | Snapshot file for unfinished discussions | you | built (0.2.0): Snapshots app |
| 66 | Name the formula in every section that uses one | you | declared |
| 67 | Home as a chat of plain message lines | you | built (default Home view; grid is an option); device test open |
| 68 | One input box always connected to every keyboard | you | declared |
| 69 | Pipelines of AI or plain programs | you | declared |
| 70 | Bots, Telegram first | you | built for Telegram (needs token); WhatsApp held back |
| 71 | WhatsApp automation held back (ban risk) | me | declared |
| 72 | Universal search, triggered by character count | you | built (0.2.0), not tested on device |
| 73 | Search places: fixed system ones plus the user's | you | built (0.2.0) |
| 74 | One root: your space, with Desktop, Downloads, Documents, cache | you | declared |
| 75 | Keep the icon grid as an option | ? | question 2 |
| 76 | Values reference and decision trace | me | offered, waiting for your answer |
| 77 | Crash reports: "KOReader exited", top menu will not open | you | open, needs `forkPreview.log` |
| 78 | HTTP inspector exits the app | you | open, probably native crash |
| 79 | Publish to GitHub | you | blocked, needs a valid token |
| 80 | Design 3D printable objects by voice through the assistant | you | partly built: design scripts in Lua, assistant writes them; voice cannot run them yet |
| 81 | 3D viewer: rotate, section, measure, outline mode for e-paper | me | built (0.2.0): outlines, turn, zoom |
| 82 | Calculations on another device of the OS, or on this one if fast enough | you | partly built: on this device only; sending jobs to other devices needs section 9 |
| 83 | Slicing and sending to a printer | me | declared |
| 84 | Merge HolyCart suit icons into the Icons app | you | built, not tested on device |
| 85 | Voice sessions run tasks, change hardware, run simulations; spoken confirmation for hardware | you | declared |
| 86 | Holes and islands in icon shapes (even-odd rings) | me | built |
| 87 | Mesh checks for printing: volume, weight by material, closed shape, overhang | me | built (0.2.0) |
| 88 | Installer script for the laptop side | you | built (0.2.0) |
| 89 | Git branch per feature: kosTitleBar, kosSearch, kosViewer3d, kosSnapshot | you | done |
| 90 | HTML report for people and LLMs | you | built (tools/kosBundle/make_report.py) |
| 91 | Debug session: breakpoints, snapshots, call profile, log | you | built, tested headless; device test open |
| 92 | ADB wrapper in the shell | you | built, tested with a fake adb; device test open |
| 93 | ADB daemon inside the OS image | you | declared (OS layer) |
| 94 | Debugger front end on the laptop (breakpoints, stepping through the bridge) | me | declared |
| 95 | Layout inspector like Android Studio | me | declared |

## Still not built, and why
- Needs your decision: chat-style Home and the always-on input box (grid kept as option?), settings groups
  (where volume and contrast go), transparency settings (meaning), the 3D animation (what to show).
- Needs a device or an account: IDE hand-off (Android intent), Telegram bot (token), Claude app (API key),
  system keyboard (fork of the launcher), GitHub push (token), five-finger depth gesture (test on the Fold).
- Needs the OS layer, not this shell: AOSP base, Java on demand, software GPU, emulated devices, Kotlin
  provider, voice sessions with tools.
- Large and not started: endless page with depth, Home canvas, dotted file versions, per-space backup,
  webcam and audio-video pipeline, pre-AI corpus, developer suite.

## Questions
1. Transparency settings: window see-through level, or a page per app showing what it is, where it came from,
   what it runs and what it can access?
2. Does the icon grid stay as an option next to the chat-style Home?
3. In your example Documents sat inside Downloads. Intended nesting?
4. Where do volume, brightness and contrast go in the new settings groups?

## Added in 0.3.0
- Bridge registry with permissions (new clients wait for approval), pipelines for the input box, Open in IDE.
- Needs a device test: Home chat view, input line, Settings app, Canvas gestures, Open in IDE.

## Added in the nine-piece run (0.5.0)
| # | Item | From | Status |
| --- | --- | --- | --- |
| 96 | Simulation harness (fake KOReader, 21+ plugins open headless) | you | built |
| 97 | Telegram bot to REST pipeline (device polls, nothing open to the internet) | you | built, needs a bot token |
| 98 | REST router with GET/PUT/POST/DELETE, routes added on the fly, approval on the screen | you | built |
| 99 | REST routes listed in Studio | you | built |
| 100 | HTTP front on this phone (127.0.0.1) | you | built, untested on device |
| 101 | Virtual adapter chain for input and output devices, with perturbations | you | built (adapters.lua, tested) |
| 102 | Link library in C for ESP32 and ATmega (to go into the embedded studio) | you | built (kosLink.c and linkproto.lua, tested against each other) |
| 103 | Embedded studio | you | declared |
| 104 | Voice commands reach every app and route | you | declared (needs voice session with tools) |
| 105 | Top-level LLM with autonomy in the sandbox | you | declared with guardrails, see osEmbedding.md 23 |
| 106 | Capability directory served by MCP | you | built |
| 107 | Entropy applet with LaTeX | you | built, Shannon stand-in |
| 108 | Folder per file with text note | you | built |
| 109 | John Doe starter app | you | built |
| 110 | Theme layer, default plus per-app | you | built, not yet applied by every app |
| 111 | Gestures inside Collections and other full-screen menus | you | built, device test open |
| 112 | Terminal minimize and Home entry | you | built, device test open; three-button bar and bottom bar open |
| 113 | Keyboard travel model and next-key button | you | built; real keyboard (input method) open |
| 114 | Touch-sized hold menu | you | built in Settings; other places open |
| 115 | Change journal and restore points | you | built |

## Added in 0.6.0 (2026-11-30)
| # | Item | From | Status |
| --- | --- | --- | --- |
| 116 | LuaJIT fix for John Doe, sandbox policy, keyboard model, adapters, kosLink (Lua 5.3 operators) | me | built, tested in texlua and LuaJIT |
| 117 | Release check parses with LuaJIT | me | built |
| 118 | Overview launcher in the main line | you | merged; APK still untested on a phone |
| 119 | Home clock moved down by one clock height (offset doubled as if the font were doubled) | you | built; device test open |
| 120 | Minimize all windows (switcher entry and gesture action) | you | built, tested headless |
| 121 | Changelog as one number between t₀ (first record) and t₋₀ (now) | you | built (Phase app) |
| 132 | t₋₀ = now as a construct of the notation, never the number −0 | you | built (`Phase.NOW`); to go into the LLM as a dimension |
| 122 | Zoom level of a simulation as decade and phase | you | built (Phase app, SimWindow `zoom`); no simulation declares a zoom yet |
| 123 | Event-driven (entropic) reminders | you | built for device events; sitting down / standing up need sensors, open |
| 124 | Lazy frames: values first, labels later | you | built |
| 125 | Stutter frequency | you | working definition only (repeats per step); yours to define |
| 126 | Experiments folder, Archimedes with a control per input | you | built |
| 127 | Snapshots numbered 0000…, overflow 9999 0000, time, device, connected devices | you | built |
| 128 | Shadow files .name / ..name | you | built in File versions (library); buttons in the app open |
| 129 | "when" looks back through what was typed | you | built for the Home input line; voice transcripts not reachable from here |
| 130 | Keys press the button you are looking at (plain key = Ctrl + key unless a text field is being edited) | you | built (keyjump.lua), tested headless; device test open |
| 131 | Majles turn protocol, Claude–Gemini sync | you | not in this repo (shared drive) |
| 133 | Old Android navigation bar: Back and Home, no Recents | you | built, shapes tested; device test open |
| 134 | Home page arrows and "Page 1 of 7" replaced by dots and swipe | you | built; device test open |
| 135 | Magic charset: one drawn stroke = one character, enrolled like a signature lock | you | built (Alphabet app + magiccharset.lua), cross-tested with Python; device test open |
| 136 | Characters through operations, output the same type as input (closed algebra, programs as rows) | you | built: reverse, mirror, flip, turn, join, blend, snap, postfix run |
| 137 | Fast strokes keep their path | me | open: KOReader reports them as swipes; kept as straight lines |
