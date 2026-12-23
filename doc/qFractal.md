# Q fractal: Q inside Q

Decided by masih on 2026-12-21; the layout changed on 2026-12-22/23 (Q at the root, the
current OS on top, older versions inside). Code: `frontend/apps/kos/qfractal.lua`,
`qsink.lua`, `qpixels.lua`, `qcentral.lua`, `qfile.lua` (pure Lua); `tools/q/qsink.lua`
(shell); menu in `plugins/q.koplugin`. Tests: `tests/kos/q*test.lua` (in-memory copies) and
the sink run on real temporary folders.

## Where things live on every device

Q sits at the root of the storage a person can reach, and KOReader sits inside Q.
An Android app cannot write to the real root `/`, so on Android the root is `/sdcard`.

| Device | Q | KOReader inside Q |
|---|---|---|
| Android (Fold 5, S23 FE…) | `/sdcard/Q` | `/sdcard/Q/koreader` |
| Kindle (jailbroken) | `/mnt/us/Q` | `/mnt/us/Q/koreader` |
| Kobo | `/mnt/onboard/Q` | `/mnt/onboard/Q/koreader` |
| PocketBook | `/mnt/ext1/Q` | `/mnt/ext1/Q/koreader` |
| desktop | `~/Q` | `~/Q/koreader` |

- Which Q is used: the folder chosen in the Q menu; else the folder KOReader sits in when it
  is named Q; else `<root>/Q`; else `<koreader>/Q` (the 2026-12-21 layout); else `<root>/Q` is made.
- Android: KOReader uses `/sdcard/Q/koreader` as soon as that folder exists (`datastorage.lua`),
  otherwise `/sdcard/koreader` as before. Nothing is moved by the app. Moving the folder is a
  step masih does, with KOReader closed. On a Kindle, KUAL's menu entry must point to the new
  place after the move.
- "Sync Q" syncs Q wherever it sits: `q-sync.sh` takes Q from its own place (`<Q>/.q/bin`).

## Levels

```
/sdcard/Q            φ0   the current operating system, read-write
  .integral          every file of every level below, with its content
  .integral.png      the same bytes as a colour image (when large)
  pinned.tsv         what is kept on top on every sink
  pathMap.jsonl      old address -> new address, one line per move
  koreader/  .q/     always on top
  Q/                 φ1   the version before, sealed (append-only)
    functions.qlink  "Q.functions": this pinned folder was moved up
    Q/               φ2   older still
```

- One chain, older inward. Every level below φ0 is sealed legacy: everyone reads it, nobody
  overwrites or deletes in it; only text logs (`.md .tsv .jsonl .log .stream .srt`) can grow.
- A level is one step of formal entropy, φ, not a span of clock time; `span.tsv` keeps the
  clock time of each sink only as a label.

## Sinking Q one level

When Q grows past a size, the whole Q goes one level in:

1. make `Q~` beside Q (two folders named Q cannot sit side by side)
2. move `Q` into `Q~/Q`
3. rename `Q~` to `Q`
4. move back up: `.q`, `koreader`, `pathMap.jsonl`, `pinned.tsv`, and every entry of
   `pinned.tsv`. Moved, never copied. A pinned entry leaves `<name>.qlink` behind, holding its
   new dotted address, and the move is a line in `pathMap.jsonl` (DotPath's reference table),
   so an old address still finds the file.
5. write `Q/.integral` (and `Q/.integral.png` when it is over 1 MB)
6. record every rename in `Q/.q/sink.log`

`tools/q/qsink.lua plan` shows all of this without changing anything; `sink` does it; `undo`
reverses the last sink from `sink.log`, and whatever the sink generated is put aside in
`Q~undone.N`, never deleted. `integrate` writes `.integral` in every level without moving
anything, for a Q that was sunk by hand. Run it with KOReader and sync closed, on a copy first.

`pinned.tsv`: one line per entry, `target \t source \t note`; target is the path on top,
source where it is now (empty = the same path in the level just sunk). "pull" moves every entry
whose source exists and whose target does not.

## Integral

- `.integral` is a `.q` container: `@file <path>` sections hold a text file exactly (a body
  line starting with `@` is written `@@`; `@end nonl` marks a file without a final newline),
  `@binary <path>` holds size and md5 (the bytes stay in their level), `@summary` sections are
  summaries a model appended. Each sink carries the lower `.integral` one level further in,
  so reading `φ0/.integral` equals reading every file of every level below.
- `.integral.png`: the same bytes as an 8-bit RGB PNG, one pixel = 3 bytes (an alphabet of
  2^24 colours), `QI` + length in the first two pixels, stored without compression so any
  viewer shows it and `qpixels.lua` reads it back exactly.
- Lazy reading: read φ0 and its `.integral`; open a lower level only if `.integral` is missing.

## Offline devices and the online node

- The full snapshot lives on one online node: the central Q on Drive (or a device with
  `full = yes` in `Q/.q/central.conf`).
- Offline devices pull only φ0 (with `.integral`): `q-sync` excludes `/Q/**` when pulling.
  Pushing still uploads everything; devices only add.
- Q menu → "Offline cleanup plan" lists files of older levels whose bytes another device or
  the central Q holds (`Q/.q/evict-plan.tsv`). It deletes nothing; deleting waits for masih.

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
- One master shapes Q: `Q/.q/master.json` names it (the first device that integrates or sinks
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
each sink and integration). It is the first thing any person or model reads in that folder.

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
