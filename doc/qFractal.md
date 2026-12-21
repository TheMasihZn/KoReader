# Q fractal: Q inside Q

Decided by masih on 2026-12-21. Code: `frontend/apps/kos/qfractal.lua` (pure Lua), menu in
`plugins/q.koplugin` (Q → Fractal levels / Go one level in / Integrate a level),
test `tests/kos/qfractaltest.lua`.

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

## Physics frame

φ replaces t. The active physics goal is to rewrite the Minkowski manifold without time,
with formal entropy as the ordering coordinate; one Q level = one φ step. Mathematics,
language (English, Italian, Persian…) and the Q script are meant to be interchangeable ways
of writing the same plan.
