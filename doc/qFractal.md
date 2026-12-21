# Q fractal: Q inside Q

Decided by masih on 2026-12-21. Code: `frontend/apps/kos/qfractal.lua`, `qcentral.lua` and `qfile.lua` (pure Lua), menu in
`plugins/q.koplugin` (Q → Fractal levels / Go one level in / Integrate a level),
tests `tests/kos/qfractaltest.lua`, `qcentraltest.lua`, `qfiletest.lua`.

## Where things live on every device

masih copies his own folders to the root of the storage a person can reach, and Q into the
KOReader folder, wherever KOReader is installed.

| Device | Own folders (root) | KOReader folder | Q |
|---|---|---|---|
| Kindle (jailbroken) | `/mnt/us` | `/mnt/us/koreader` | `/mnt/us/koreader/Q` |
| Kobo | `/mnt/onboard` | `/mnt/onboard/.adds/koreader` | `/mnt/onboard/.adds/koreader/Q` |
| PocketBook | `/mnt/ext1` | `/mnt/ext1/applications/koreader` | `/mnt/ext1/applications/koreader/Q` |
| Android (Fold 5, S23 FE…) | `/sdcard` | `/sdcard/koreader` (data folder; the APK is not reachable) | `/sdcard/koreader/Q` |
| Second Android instance | `/sdcard` | `/sdcard/<appname>` | `/sdcard/<appname>/Q` |
| reMarkable | `/home/root` | `/home/root/koreader` | `/home/root/koreader/Q` |
| Linux/macOS desktop | `$HOME` | `~/.config/koreader` (AppImage, Flatpak) or the folder it runs from | `<that>/Q` |

The roots come from each device's `home_dir` in `frontend/device/*/device.lua`; the KOReader
folder is `DataStorage:getDataDir()` made absolute (on e-readers KOReader runs from its own
folder, so it is the current folder). The Kindle path was checked against the KOReader
install guides; check it again on the device itself the first time.

Which Q is used, in order: the folder chosen in the Q menu, then `<kodir>/Q` if it exists,
then the old `<storage root>/Q` if it exists (so the Fold keeps working until Q is moved),
then `<kodir>/Q` is created. Nothing is moved automatically (see the 2026-12-16 incident).

"Sync Q" syncs Q wherever it sits: `q-sync.sh` takes Q from its own place (`<Q>/.q/bin`).

## Levels

```
<kodir>/Q            φ0   sealed, append-only   integral.md = ∫ of φ1..φn
<kodir>/Q/Q          φ1   sealed, append-only   integral.md = ∫ of φ2..φn
<kodir>/Q/Q/Q        φ2   active desktop, read-write
```

- One chain: each level holds at most one inner `Q`. The deepest level is the active desktop.
- Updating the OS = going one level in: the active level is sealed (`.sealed`), a new empty
  inner `Q` opens. Nothing is moved or copied, so no update rewrites old files on any device.
- Sealed levels are legacy code: everyone reads them, nobody overwrites or deletes in them.
  Only `integral.md`, `span.tsv` and text logs (`.md .tsv .jsonl .log .stream .srt`) can grow.
- Each level is one step of formal entropy, φ, not a span of clock time. `span.tsv` keeps
  the clock time of each open and seal only as a label: `φ \t open|seal \t clock \t note`.

## Integral and lazy reading

- To integrate level φk: read everything in φk+1..φn (`integrand`, cut at a byte budget,
  16 KB by default), write a summary, append it to `φk/integral.md` as a new section.
  The integrand also quotes the nearest deeper integral, which already covers what is below it.
- To answer something (a person or a language model): read `φ0/integral.md`. If it answers,
  stop. If not, go one level in and read the next integral. A deeper level is never read
  when a shallower one answered. Hops = levels opened; a file in `Q/Q/x` is 3 hops away.
- This is how a model's memory is fitted: only the bytes it needs, when it needs them, taken
  straight from the data, and when an integral is not enough it reads the level below
  instead of guessing.

## Central Q on Google Drive, one master

- The heart of the OS is one Q folder on Google Drive: the Q of the main account
  (the one spelled with two s), shared with every other account that has a device.
  Every device's Q, and every other Drive's Q, goes into it.
- Each device keeps the id of that Drive folder in `Q/.q/central.conf` (not in this public
  repository):

  ```
  remote = gdrive
  root_folder_id = <id from the folder's Drive link>
  ```

  `q-sync.sh` and `q-sync.ps1` then sync against that folder (`gdrive,root_folder_id=<id>:`)
  instead of `gdrive:Q`. Devices only add (`rclone copy`, never delete).
- One master shapes Q: `Q/.q/master.json` names it (the first device that goes one level in
  becomes master). Only the master seals levels, writes integrals and merges duplicates.
  Other devices only add files; their menu says who the master is.
- Shift: when the master opens a new level it appends a line to `Q/.q/shift.jsonl`
  (`phi`, `active`, `clock`, `by`). Any model that connects to Q reads the last line first:
  that is the current root of the OS for it.

## Dedup into byte-size chunks

- Files are cut into content-defined chunks (rolling hash over 48 bytes; 1 KB min, about
  4 KB on average, 16 KB max). The same bytes give the same chunk wherever they sit, so an
  insert at the top of a file changes one chunk, not all of them.
- A chunk is stored once (`Q/.q/chunks/<2>/<hash>`); a file becomes a recipe
  (`Q/.q/recipes/<path>.tsv`, one `hash \t size` per line) and can be rebuilt byte for byte.
- Overlaps between temporal neighbours (same level or the next) are listed first and
  deduplicated first: what sits close in φ was made close together.
- Chunks shared by several files are the overlaps: Q menu → "Overlaps between files"
  writes `Q/.q/dedup-report.md` (changes nothing). The master, a person or a model, reads it,
  merges what overlaps and decides where a new Q level fits.
- Chunks + recipes are also the compact form to publish later as a GitHub repository.

## level.q: the small file in every level

Every level has `level.q`, generated (Q menu → "Write level.q in every level", and after
each "Go one level in"). It is the first thing any person or model reads in that folder.

```
#!q 1 Q2 clock=2026-12-21T14:10Z pending=1 phi=2 sealed=no
@prompt
(the rules below, for any model)
@csv index
address,path,kind,bytes,phi,lang,deferred
Q2.Notes.plan.fa.md,Q/Q/Notes/plan.fa.md,file,812,2,fa,
Q2.!summarize in Persian.md,Q/Q/!summarize in Persian.md,file,40,2,,pending
@tsv span
2	open	2026-12-21T14:10Z	from menu
@latex
\phi_{2} : \text{level Q2}, \text{hops} = 3
```

- One container, typed sections: `@prompt`, `@csv`, `@tsv`, `@latex`, `@md` (more types can
  be added; unknown ones are kept). A body line starting with `@` is written `@@`.
- The index is CSV (RFC 4180): dotted address (Masih's dotted paths: `Q2.Notes.plan.fa.md`),
  path, kind, bytes, φ, language, deferred state. Only the level's own entries; deeper levels
  have their own `level.q`.
- Named `level.q`, not `.q`, because `Q/.q/` is already Q's metadata folder.

## Prompts in names: deferred computation

- A file or folder whose name starts with `!` is a task left for whichever model reads Q
  later. Its name (and its text) is the prompt: `!summarize this level.fa.md`.
- The model writes the answer, append-only, into the same name with `=`:
  `=summarize this level.fa.md`. Until then the index marks the task `pending`.
- Language tags in names: `.fa`, `.en`, `.it`, `.de`, `.ar` before the extension.
- So giving a model the address of a Q folder is enough: it reads `level.q`, follows the
  prompt there, does the pending tasks, and goes deeper only when the integral is not enough.
  `!`, `=` and `.` are allowed in names on FAT, exFAT, ext4 and Android storage.

## Physics frame

φ replaces t. The active physics goal is to rewrite the Minkowski manifold without time,
with formal entropy as the ordering coordinate; one Q level = one φ step. Mathematics,
language (English, Italian, Persian…) and the Q script are meant to be interchangeable ways
of writing the same plan.
