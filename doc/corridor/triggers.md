# Triggers: every way of telling the phone to do something

`frontend/apps/kos/triggers.lua` is one layer for all input "languages": voice, camera, motion,
Wi-Fi, touch, anything later. Adapters turn a sensor into **symbols**; symbols go into one
**stream** per modality; a **pattern** (a sequence of symbols) runs an action.

| part | what it is |
|---|---|
| trigger | `{ modality, pattern, do }` in `Q/triggers.json` |
| symbol | a string (`"blink"`, `"shake"`, a spoken word) or a number (a digit of a code) |
| pattern | `"blink×3"`, `"tap*2 long"`, `"ta ti ta"`, or `{ base = 3000, code = 4242 }` |
| do | as voice buttons: `builtin:…`, `dispatcher:…`, `app:<package>`, `event:<Name>` |

Symbols closer together than `gap` seconds (default 1.2) form one sequence; a pause ends it.
A pattern that a longer one starts with (`blink` vs `blink×3`) waits for the pause before it runs.

**Any base.** A code is just a number written in base N: 3 blinks is base 1; a morse-like code
over 10 or 20 different gestures is base 10/20; an alphabet of 3000 sounds or face/hand shapes is
base 3000 (`Triggers.toDigits(n, base)`). Your own private command language is a set of patterns
nobody else knows, always on.

## Adapters (interfaces; sensors come later)

| modality | feed | emits |
|---|---|---|
| voice | `feedWords(text, t)`: every finished sentence (VoiceCommands does this when a sentence is not a voice button and a voice trigger exists) | each normalized word |
| camera | `feedEye(open, t)` from any eye/face detector | `blink` (closed ≤ 0.4 s), `eyes_closed` |
| motion | `feedAccel(g, t)` acceleration without gravity | `shake` (≥ 1.6 g, 0.35 s debounce) |
| wifi, touch, … | `Triggers.emit(modality, symbol, t)` | anything |

A new sensor needs only an adapter that calls `Triggers.emit`. Call `Triggers.tick()` from a
periodic loop so a pattern waiting for its pause runs on time.

Voice buttons (`Q/voice/commands.json`, `apps/kos/voicecommands.lua`) are unchanged: they are the
voice adapter's one-sentence form. Tests: `lua tools/corridor/triggers_test.lua`.
