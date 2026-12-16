# Window manager (2026-12-16)

Masih: aspect-ratio problems everywhere (white flash under the search bar, apps not fitting, a hang
after Back in Q). Fix it from the base with one light, beautiful window manager that handles every edge
case, is reprogrammable by an AI later, and is built in rings.

## Rings (the "onion" layers)

| Ring | What | Where |
|---|---|---|
| 0 Geometry | Pure solver: screen + windows + rules → one rect per window + fillers. Every pixel belongs to exactly one rect (mask rule). | `frontend/apps/kos/layoutsolver.lua` (built, 73 tests) |
| 1 Rules | A plain table the AI rewrites: split threshold, 1/3 : 2/3, minimum sizes, overflow. | `Q/settings/windowRules.lua` (optional; defaults in the solver) |
| 2 Placement | Applies the rects to real widgets: AppWindow, Workspace (split view), Overview, Dock, keyboard. Paints fillers with the theme background. | to wire (Antigravity) |
| 3 Events | Re-solves on: fold/unfold, rotation, keyboard show/hide, window open/close/focus, DeX/external display. Nothing else, no timer. | to wire (Antigravity) |
| 4 Look | Titlebars, switcher, animations (fuse/burn later). | existing wintitlebar.lua, windows.lua |

Rule for every ring: stateless. Layout = f(Screen, Windows, Rules); the same input gives the same picture.

## Edge cases the solver covers (tests in `tools/corridor/layoutsolver_test.lua`)

Fold folded 904×2316, open 1812×2176, open with keyboard, S23 FE landscape with cut-out insets,
external 1920×1080, Kindle 1072×1448, a tiny 300×200 window; 0, 1, 2, 3 and 6 windows; fixed aspect
ratios (letterboxed, leftovers become fillers, never white); keyboard as its own area; focused window
always visible; windows that do not fit go to the switcher.

## Default Corridor everywhere (design, not built)

- `Q/apps/corridor/<version>/` holds each version; `Q/apps/corridor/current` names the default.
- Every device runs `current` unless it has `Q/devices/<device>/corridor.pin` (an explicit other version).
- Q sync carries versions to all devices; a new `current` is installed on next start (APK: one tap until
  the Shizuku fork makes it silent).

## Devices

Now: Fold 5.0, Fold 5.1, S23 FE (Android). Next: Kindle (KOReader build). Later: Windows simulator.
