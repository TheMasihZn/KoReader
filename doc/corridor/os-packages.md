# One-file OS packages (`.kos`) — design (masih, 2026-12-12)

## Idea
Every operating system / layer is ONE file with the extension `.kos`. KOReader recognises it:
tapping it in Files (or opening it from Android, where KOReader is the default app for `.kos`
and `.record`) installs it. KOReader has storage access, so one file can update the whole system.
File names state the target device + firmware (e.g. `_kindlehf_firmware-5.16.3-and-newer_`).

## Format (built: apps/kos/onlineupdate.lua)
A zip: `package.json` (`name`, `id`, `branch`, `base`, `files`, `date`) + `files/<path>`, path
relative to KOReader's folder. Install = syntax-check Lua, back up replaced files to
`<data>/packages/backup/<name>-<id>/`, copy into place, ask for restart. Undo = put the backup back.
Online channel: release `kos-update` of TheMasihZn/koreader (workflow kosUpdate.yml), checked
20 s after start, every 12 h, only when already online.

## Next: named systems and switching (not built yet)
Several systems side by side, each with a name (e.g. "Friday", "Jarvis"), each its own `.kos`.
* Switching Friday -> Jarvis: Jarvis comes up first; then, in the background, Friday is closed
  and set aside, and its snapshots are folded into one "integral" of the information and the
  changes Friday made to the system. Next switch back, the same for Jarvis.
* All of this is recorded automatically into `.record` files: snapshots, the process view
  (inputOutputVisualizer / tree), screen recordings (screenCam) — one `.record` per session.
  The chat is the main store of what was done and why; `.record` files follow that shape.
* A `.record` viewer ships inside the system; KOReader opens `.record` by default.

## Running what is inside (built: apps/kos/runner.lua)
Compiled files stay openable. Tapping a `.kos` or `.record` in KOReader offers "Run what is inside":
KOReader lists the runnable things in it (.apk, .kos, .sh, .lua, media/html/pdf, or `run:` lines of a
`.record` header) and, on a tap, sends the run request to Android (installer, Termux RUN_COMMAND,
default app) or to the Kindle's Linux (sh).
