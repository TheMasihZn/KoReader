# QUI and QState

QUI is the script of the UI: one line of text is one command. QState is what it changes: one active state,
saved only as its changes. Design and open decisions: the "QUI and kernel" design doc in the Master project.

| File | What it is |
|---|---|
| `frontend/apps/kos/qstate.lua` | the state and its log; pure Lua, format described at the top |
| `frontend/apps/kos/qui.lua` | the commands; pure Lua, list at the top |
| `frontend/apps/kos/quisentence.lua`, `quiwords.lua` | a sentence in plain language to commands; `functions/quiSentence.function`, `tests/kos/quisentencetest.lua` |
| `plugins/qui.koplugin` | the window, the panels, the files |
| `tests/kos/qstatetest.lua`, `tests/kos/quitest.lua` | `luajit tests/kos/qstatetest.lua` from the repo root |
| `kernel/qcore` | the same state in Rust, for programs outside Lua; C interface in `qcore.h` |
| `functions/qState.function` | the behaviour in plain words, with cases that every version must answer the same |

## Rules

1. State(n) = State(n − 1) + 𝛛(n), and State(n − 1) = State(n) − 𝛛(n): every change keeps the old value.
2. Lines are only appended. Undo and "back to a snapshot" append the opposite change.
3. Each device writes only `Q/.q/state/<stream>/<its instance>.jsonl`. The state is the sum of all files in
   (phi, by) order, so any transport works and the order of arrival does not matter.
4. phi is a counter, not a clock. `t` is a label.
5. A synced file is data. It is parsed, never executed, and QUI has no command that runs Lua or a shell.
6. Nothing runs while idle: files are read when a command runs.
7. Undo covers the state, not the world. A sent message or a deleted file outside the state does not come back.

## Streams

`desktop` belongs to QUI (`panel.*`, `corridor.*`). `speech` belongs to the live state of speech (`speech.*`).
`signals/<yyyy-mm>` belongs to the executor (`in.*`, `out.*`, apps/kos/executor.lua): one line for each signal, with ∂S as `dS`.
A new program takes its own stream or its own path prefix.

## q.reference and q.0__md

`q.reference` (in any level of Q) names corridors: `id <tab> target <tab> title`. QUI only reads it; names made with
`panel new` go to the log. `q.0__md` is the state written out for people and models. It is rewritten on `sync` by the
master of Q (by any device while there is no master). Do not edit it.

## The kernel

`kernel/qcore` (Masih chose a Rust library on Android on 2026-12-22) has no dependencies and reads and writes no files:
the caller appends the lines it returns and feeds them back. Build and compare with the Lua version:

    cargo build --release --manifest-path kernel/qcore/Cargo.toml
    luajit tests/kos/qcoretest.lua            # saved cases, then 3000 random ones; [cases] [seed] to repeat a run

For the phone: `kernel/qcore/android.sh <folder>` makes `libqcore.so` with the Android NDK.

One difference is allowed: a number whose exact value lies halfway between two 17-digit texts is rounded up by LuaJIT
and to even by C and Rust. Both texts read back as the same number.

In UniOS, `frontend/apps/kos/qcore.lua` loads it. The APK workflow (repository IntellijCommunityAndroid) runs
`android.sh`. `QUI kernel` replays this device's log in both versions, runs the same commands in both on a copy in
memory, and says whether they agree and how long each took. It writes nothing.

## Sentences

QUI > "Sentence…", the gesture action "QUI: say it in a sentence", or event `QuiSentence` with the text. By voice: teach
a voice button, choose "The rest is a command for QUI"; the words after your word are the sentence. Nothing is bound
until you teach it.

A sentence is read from the log (you confirmed it before), else by its words (Persian, English, Italian, German), else
by the model on the device. Its commands are always shown first: Run, Correct, Cancel. What you run or correct is kept
on the change as `sentence` and `commands`, and is known the next time. The numbers measured are in the function.
The model alone is often wrong, so read the command before you run it.

## Not done yet

UniOS still runs `qstate.lua`. It can move to the kernel once `QUI kernel` agrees on the phone.

No checkpoint: a device replays the whole log when it starts (20,000 changes took about 0.5 s on a cloud PC; not
measured on a phone). Windows of panels opened on another device open here only on `resume`. Not tried on Android.
