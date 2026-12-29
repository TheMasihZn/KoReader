# UniOS changelog

One section per version. The release script copies the section matching `kos/VERSION` into the release notes.
Write what changed in plain facts, one line each.

## Unreleased
- Share through Q (`frontend/apps/kos/qshare.lua`): hold a file or folder in Explorer, or select several and tap Share. A copy goes into Q/Shared, which the other devices get with the next sync; the original stays, nothing in Q is overwritten, keys and passwords are left out. Files in Q show which devices have them. The left pane lists Q and Shared.
- On Android the bar at the bottom is as high as the rows that Android's own taskbar can cover, so nothing else gets hidden when it slides up.
- Menu rows of plugins ("Open with…", "Send to laptop") close the menu in a window of Explorer too.
- Diode rectifier (`plugins/dioderectifier.koplugin`): the first program translated from MATLAB. Every number equals GNU Octave's run of the original (`translations/diodeRectifier`). `frontend/apps/kos/mat.lua` holds MATLAB's arithmetic once for all translated programs. Method: `functions/translateProgram.function`.
- `tests/kos/cboundarytest.lua` keeps C calls out of UniOS's own code, except the loader of the Rust kernel.
- QUI understands a sentence (`frontend/apps/kos/quisentence.lua`, button "Sentence…"): plain sentences in Persian, English, Italian and German by their words, the others with the model on the phone. The commands are shown before they run and can be corrected; a confirmed sentence is known the next time. By voice through a voice button of your own ("The rest is a command for QUI").
- Live state and its word vectors are saved as functions (`functions/liveState.function`, `functions/wordVectors.function`), with a Python version (`tools/livestate.py`).
- Live state app (`plugins/livestate.koplugin`, `frontend/apps/kos/livestate.lua`): everything said or typed joins one active state, an arrow on the unit sphere. Later sentences can change earlier ones, in Persian and English: "go back two words and replace it with …", "دو کلمه برو عقب و با … عوضش کن", delete, undo, "go back three words and run that" (runs voice buttons and triggers). Three views: Sphere, Codes (word codes, 51 cells), Numbers (the vector, its turn, qubit 0). Step or play through the frames; a snapshot is marked good, bad or other.
- The stream is append-only and saves only the change of each frame, so a frame minus its change is the one before: `Q/.q/state/speech/<day>/<device>.jsonl`, written with `qstate.lua`. Devices share one state; a new one starts each day or after 500 words. Setting `kos_live_state`, on by default.
- Word vectors follow meaning (`frontend/apps/kos/gemmavectors.lua`): they are read from the word table inside the Gemma 3 1B file on the phone, without running the model, so کتاب and book lie close together. Without that file they follow the spelling; the window says which kind it shows.
- Windows look (setting `kos_win_look`, on by default; Home menu > "Windows look", Settings, or hold the desktop): a desktop with wallpaper and icons is Home, a taskbar replaces the Back and Home bar in every app window, and a Start menu lists all apps (Pinned, All, power). Hold an app to pin it. Dark in night mode. Overview opens from the search button on the taskbar.
- The Windows look uses no Windows code or artwork: sizes follow Microsoft's published design guidance, glyphs are the Fluent UI System Icons (MIT, `resources/icons/FLUENT_LICENSE`, made by `tools/winIcons.py`), the wallpaper is drawn by UniOS.
- Title bar: the app's icon before its name, thinner glyphs; a button without a callback is left out; optional menu button at the far left.
- Files looks like the Windows File Explorer (`frontend/apps/kos/winexplorer.lua`): caption, back/forward/up, address bar, search, a command row, a left pane on wide screens, file type icons, sortable date, type and size columns, and the taskbar. The first start switches the list to plain rows; covers are back under View.
- Menus and message windows follow the Windows look: menu entries without lines, bordered buttons, the main button in the accent colour, coloured notice icons, Fluent icons in the top menu.
- One bar at the bottom: with the Windows look the voice strip is part of the taskbar. The back arrow and the four voice dots stand at its left end (tap the dots to dictate); while someone speaks only that part is redrawn. On Android the taskbar has its own rows of the screen (`ui/dock.lua`), so it stays in books, lists and under the keyboard, and windows no longer draw one each. Without the Windows look, or with the navigation bar off, the voice strip is as before.
- Window controls at the bottom of each window, in thumb reach (setting "Window controls", `kos_win_controls`; the top is still possible). The bar is also the handle the window is dragged by. Beside minimize, maximize and close it always shows one-tap float and split; swap, rotate, transparency and app pair show where they apply. Narrow windows leave out the least important ones, which stay in the window menu.
- Taskbar: a Task View button lists all windows and desktops. In a low window (docked window plus keyboard) Files keeps one row of buttons, so the list has space.
- Window and dialog buttons follow Windows 11: thin glyphs, a pressed button turns grey, close turns red. Pop-up lists have the same small corners as dialogs.
- Files and the desktop keep clear of a bar at the side and of docked windows (`Windows.workArea()`, event `WorkAreaChanged`).
- Files on the taskbar, tapped inside a book, opens Files instead of the desktop. Switching the Windows look inside a book no longer raises an error.
- Programs made in Claude Code or with another AI (`frontend/apps/kos/claudeprograms.lua`): they are listed in Start, Home and search, and each new one gets an icon on the desktop. A tap opens it in its sandbox; voice, REST calls and QUI cannot start one. Needs an APK with the "Claude" or "AI" tab in All apps.
- Taskbar on a folded phone: search and Task View no longer lie on top of Wi-Fi and battery. A narrow bar leaves out the date, then Wi-Fi and battery, then Task View and search (both are still reached from Start).
- History, Favorites, collections and search results have the Windows look (`frontend/apps/kos/winlist.lua`): the window bar in thumb reach, file type icons, no lines, grey details. The first start switches them from covers to plain rows once. On a folded phone History shows only the date, or the time for today.
- The panel at the bottom of a book, text fields and check boxes follow the Windows look: chosen options in the accent colour, tabs on a grey bar, a line in the accent colour under the field being typed in.
- The float button of a floating window shows a dock icon; Files has no minimize and maximize buttons any more.
- Fix: "Quick toggles" (now "Quick settings") and other plugin windows in the Home search did not open while an app window was open.
- Fix: on a folded phone the main button of a dialog was blank when its text needed two lines.
- The desktop shows each program as its last picture, enlarged, with its icon in the middle (`frontend/apps/kos/lastframe.lua`). The picture is taken when a program leaves the screen. Hold an empty spot on the desktop to go back to bare icons.
- Back: a round button in the accent colour on the taskbar. It does what Android's own Back does, one step at a time; from Explorer or a book both now end on the desktop instead of asking to exit. A long press goes straight to the desktop.
- The drawn wallpaper has no visible steps any more (`frontend/apps/kos/winwall.lua`): every pixel is computed with a little noise, once per screen size, in the background, and kept as a file.
- One name: everything that said Corridor OS, KOReader OS or KOReader now says UniOS, in every language (`frontend/apps/kos/brand.lua`, in gettext), and Files is called Explorer. KOReader's name stays where it means KOReader: its licence, server, wiki and forum. Folders, settings and package names are the same.
- A long press on the desktop fits the interface to the size of the window, together with the menu it opens (`DisplayProfiles.rescale`; Interface size menu: "Fit to the window on a long press on the desktop"). The bar at the bottom follows the scale of a smaller window by itself; it kept its old height before.
- Choosing a file or folder opens one more window of Files with everything it can do (`frontend/apps/kos/choosefile.lua`), with a name field, file types and the buttons below the list. All of UniOS uses it, ALM too, where a button leads on to Android's own picker for files in other apps. Other programs ask with a file in `pick/` and `kos:pick/<id>`; `kos:show/<path>` shows a file in Files.
- Files in a window is the whole Files now (`frontend/apps/kos/filesview.lua`), with its own folder, history and selection. All instances follow each other and changes made by other programs, and share one clipboard.
- Themes: a list longer than the window scrolls, so the taskbar stays on screen.
- Fix: opening the top menu failed when the Focus plugin was on (a loop variable hid the translate function).
- Fix: bringing back a minimized window that holds a text box closed KOReader.

## 0.6.0 (2026-11-30)
- Fix (found while building this): five apps used Lua 5.3 operators (`//`, `&`, `~`, `<<`) and `string.pack`, which LuaJIT (what KOReader runs) cannot parse: John Doe, sandbox policy, keyboard model, adapters and kosLink would not load on the phone. Rewritten in plain arithmetic; same results (keyboard travel 3.046 → 1.759, kosLink still agrees with the C version). The release check now parses with LuaJIT instead of luac 5.1, and `tests/kos/run.sh` does too.
- Overview home screen (branch overviewLauncher, 20 Nov) merged into the main line: Android home app, one search field over the wallpaper, a contact plus every message with them in time order.
- Home: the clock is drawn in the page, moved down by one clock height (setting `kos_home_clock_offset`, in clock heights; 0 puts it back in the title bar). The bar keeps the date.
- Window switcher: "Minimize all" (also a gesture action, "Minimize all windows"). One Home for all windows, not one per window.
- Phase app and the t₋₀ construct (Masih notation): records are indexed t₀, t₁, … forward and t₋₁, t₋₂, … backward (t₋₁ = the last record); t₋₀ = now, the record that has not happened yet, ∂_t(last record → now) = 0. One number: where the last record sits between t₀ and t₋₀, plus the time since it. Records come from the change journal, shipped inside the app. Zoom calculator: decade and phase; simulation windows can show their zoom level (`zoom` in SimWindow.open).
- Reminders app: reminders fire on events, not times (coming back, charger in or out, online or offline, a book or an app opening, Home, every N page turns); once or every time.
- Frames app: type raw values now, label them later (lazy evaluation). Repeats grouped and summed (10, 10, 10 → 30), near-zero sums count as zero, stutter count with a working stutter frequency. Append-only `kosFrames/frames.record`.
- Experiments app: Archimedes volume and density three ways (overflow, hanging scale, kitchen scale), a spinner for every input, results live, formulas in Masih notation, runs logged to `experiments/archimedes.record.csv`.
- Snapshots are numbered: 0000, 0001, …, after 9999 comes 9999 0000 (never 5 digits). Each states the time (UTC), this device and the devices connected to it. Old snapshots still open.
- File versions: shadow files. `.name` = open and being worked on (temporary workspace), `..name` = a correction of the shadow; commit writes the deepest shadow as one signed version, discard drops them.
- Home input line: "when" (or "کی") looks back: what you typed, newest first ("when gemma" filters), the newest snapshot, and how many values in Frames still wait for a label. Everything typed is kept (last 200 lines).
- Every app opening now sends the event `KosAppOpened` with its id.
- Alphabet app (magic charset): your own alphabet, one shape drawn in one stroke = one character. Enrol by drawing it three times (like a signature lock), then say what it means: text, an operator (`op:join`) or a command (`cmd:open gemma`). Write with it on a drawing pad; Run treats the row as a program (postfix), Send gives its meaning to the Home input line. The algebra is closed: reverse, mirror, flip, turn, join, blend take characters and give a character (a known one when the result looks like it), so outputs feed back in as inputs. Same alphabet file and byte-identical results as the Python reference in TheMasihZn/magicCharset (`frontend/apps/kos/magiccharset.lua`).
- Old Android navigation bar (4.x) at the bottom of every app window: Back and Home only, no Recents/Overview button. Black bar, white icons drawn from rectangles (same on e-ink and the Fold). Back closes the window, Home goes Home (on Home: the first page), hold Home for open windows. The title bar drops its own Home button while the bar is on. Settings: `kos_navbar`, `kos_navbar_style` (dark/light), in the Home menu.
- Home pages: "‹ Page 1 of 7 ›" replaced by page dots (○ ● ○); swipe left or right to change page.
- Keys press what you are looking at: unless a text field is being edited, a plain key counts as Ctrl + that key and presses the on-screen button whose label starts with it (Q → Quit; two buttons on "g" wait for the next letter). Inside a text field letters type, and Ctrl + letters reach the buttons. Keys that match nothing go to the app as before. Setting `kos_keyjump`.

## 0.5.0 (2026-11-17)
- Simulation harness `tools/kosSim/sim.lua`: every bundled plugin loads and opens headless; a missing `require` is an error.
- REST router: Telegram bot (the phone polls, only listed chats), HTTP on 127.0.0.1, routes added on the fly, approval only on the screen, list in Studio.
- Virtual adapters: chains of perturbations ending in a real device over kosLink, held until armed. kosLink in Lua and C (ESP32, ATmega), tested against each other.
- Sandbox policy for the embedded model: allow, confirm, deny; hardware, network, packages and deleting ask first.
- Capability directory (generated) and an MCP server so the model can look things up. Release carries capabilities.json and .md.
- Entropy applet (LaTeX, Shannon stand-in), folder per file with a text note, John Doe starter app, themes (default plus per-app).
- Gestures you assigned now work inside full-screen menus such as Collections (setting kos_menu_gestures).
- Terminal: minimize button (the shell keeps running) and an app entry on Home.
- Hold a setting: a big touch menu. Keyboard: model for finger travel and a next-key button on the toolbar.
- Change journal and restore points (`tools/kosBundle/journal.sh`).

## 0.4.0 (2026-11-17)
- Debug session: breakpoints with conditions, snapshots of the variables, post-mortem on errors, most-called
  functions, timing spans, a log file. Debugger app with report, breakpoints and ADB devices.
- ADB wrapper: devices, connect, shell, logcat, install, push, pull (needs an `adb` program).
- HTML report of the whole ledger, for people in a browser and for LLMs (`report.html` in the release).

## 0.3.0 (2026-11-17)
- Home is now a chat of plain lines (name and one line of what it does) with an input line at the bottom; the icon
  grid is kept under Home view. Typing on a connected keyboard opens the input line.
- Input pipelines: first word picks one (`open gemma`, `bot hello`), otherwise it is a search. Telegram step needs
  settings `kos_telegram_token` and `kos_telegram_chat`.
- Settings app: Time, Space, Energy, entries ordered by entropy, search by any name, classic menu at the bottom.
- Canvas app: endless page, drag to pan, hold to put a note or an app anywhere.
- Open in IDE in the file menu (Android intent, package set by you).
- File versions app: dotted copies and a change log per file.
- Bridge registry: every client gets an id; new ones wait until approved (`python3 registry.py approve <id>`).

## 0.2.0 (2026-11-17)
- Windows 11 style title bar on every app window: minimize (window stays in the switcher), maximize or
  restore (window shape), close. Panes in the split view keep their own bar. Setting `kos_win11_titlebar` off
  brings the classic bar back.
- Universal search: results follow the text after N characters (default 2, setting), searches Home apps,
  the home folder, Desktop, Downloads, Documents and folders you add. Dispatcher action "Search apps and files".
- 3D viewer: open STL files and Lua design scripts, outline view, turn and zoom, size, volume, surface, weight
  by material, closed-shape and overhang checks, Export STL.
- Snapshots: save where an unfinished discussion stands as one Markdown file; read it back.
- Install script `installKos.sh` for the laptop side.

## 0.1.1 (2026-11-17)
- Icons: new "Suits..." library with the 302 Holy Cart suit symbols (from TheMasihZn/HolyCart). Tap one to open
  it as a drawing you can change and save; hold to read its formula and parameters.
- Icons: shapes can have holes and islands (even-odd rings), kept when saving as SVG and as a drawing.
- Notes: sections 9 to 20 of `doc/osEmbedding.md`, item ledger `doc/osItems.md`.

## 0.1.0 (2026-11-17)
- First versioned release. Contains every app and shared library built so far.
- Home is the landing screen; icons are movable; window shape per app.
- Input layer, Logcat, debugger with crash trail, Share with laptop bridge, Preview thumbnails.
- Pendulums and Light lab (double slit), LaTeX art library, physics library, simulation window.
- Common library for "needs / under development" notices.
- Release packaging and CI (this file, `kos/VERSION`, `.github/workflows/kosRelease.yml`).
