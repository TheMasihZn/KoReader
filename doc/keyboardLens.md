# Content under a keyboard stays visible

What a keyboard covers is bent into the space the keyboard leaves free. The program under it draws its full, unbent
picture and never learns of it. Touches, mouse and stick go through the same mapping, backwards.

| Keyboard | What happens |
|---|---|
| docked | nothing; the program has its own room |
| split | the whole covered band goes into the gap between the halves, whatever the gap's shape |
| floating, reach | the content bends around the keyboard, like light around a black hole |
| a window that says `flows_around = true` | not bent; it lays its text and items out around the keyboard |

The switch is in the keyboard menu, "Show what the keyboard covers" (setting `keyboard_lens`, on by default).

## Mapping 1: a gap of any shape

C is the covered band. For a row y of the gap, L(y) is its free length, A(y) the free area above it, A the whole free area.

    screen -> source   u = (free length left of x) / L(y)     v = A(y) / A      source = (C.x + u C.w, C.y + v C.h)
    source -> screen   y: the row where A(y) = v A            x: the place in it with u L(y) to its left

*Why nothing is lost.* A grows by L(y) per row, so v never falls and rises wherever a row has room; within a row u rises
with x. So each source place has exactly one screen place. The area changes by (du/dx)(dv/dy) = (1 / L)(L / A), the
constant 1 / A: every part of the covered picture gets the same share of the gap. (Knothe-Rosenblatt map between two
even distributions.)

Two free pieces beside each other, or rows without room, need nothing special.

## Mapping 2: around a floating keyboard

K is the keyboard, O a wider rectangle around it (0.6 of its size on each side, cut at the screen and at a dialog that
must stay straight). All of O's picture goes into the ring between K and O.

    pole on each axis    c = K.lo + K.size l / (l + r)        l, r: room between K and O on the two sides
    on a ray from c      rho = distance (1 = edge of O),  a = edge of K,  k = a^2 / (1 - a)^2
    screen -> source     s = rho - k (1 - rho)^2 / rho
    source -> screen     rho = 2k / (2k - s + sqrt(s^2 + 4k (1 - s)))

*Where it comes from.* Einstein's point lens is s = rho - a^2 / rho, with a the Einstein ring. The factor
(1 - rho)^2 / (1 - a)^2 fades it out towards the edge of O. The ring is laid exactly on the edge of the keyboard.

*Why it has an exact inverse.* s(a) = 0, s(1) = 1, s'(1) = 1 and s' = 1 + k (1 / rho^2 - 1) >= 1 for rho <= 1. So s rises
all the way and no two places share a picture; at the edge of O place and slope match, so there is no seam. Multiplying
by rho gives (1 - k) rho^2 + (2k - s) rho - k = 0; its root between a and 1, written without a division by 1 - k (which can
be 0), is the formula above.

*The pole* keeps its place when K is scaled up to O, so a keyboard at the edge of the screen has its pole on that edge.
A keyboard as wide as O is bent around on the other axis only.

## The code

| File | What |
|---|---|
| `frontend/apps/kos/lens.lua` | both mappings, pure arithmetic |
| `frontend/apps/kos/lenswarp.lua` | the picture: tables made once per keyboard place, 4 samples per pixel, 1 while dragging |
| `frontend/apps/kos/lensview.lua` | puts it into UniOS: keeps the unbent picture, maps gestures, keeps dialogs straight |
| `frontend/apps/kos/flowaround.lua` | text and items around rectangles |
| `frontend/apps/kos/overlap.lua` | priorities: 1 and more never overlap, 0 and less may |
| `doc/keyboardLens/lens.js` | JavaScript |
| `doc/keyboardLens/KeyboardLens.kt` | Kotlin, with the bending as an AGSL shader |

For other parts of UniOS, `require("apps/kos/lensview")`:

- `toSource(x, y)`, `toScreen(x, y)`: always give a place; unchanged where nothing is bent.
- A pointer keeps its unbent x, y and is drawn at `toScreen(x, y)`. It slows down in the bent part by itself.
- A widget put into the gap of the split keyboard gives `widget:covers()`, the rectangles it really fills. The content is
  bent into the rest. Without it the widget counts as filling the gap, and nothing is bent.
- `KbdPlace.keyRects(place)`: the parts of the screen that keys fill.

## Measured (computer without a graphics chip, 2026-12-23)

| | prepare | each picture |
|---|---|---|
| split, 1812 x 650 | 1.1 ms once | 2.6 ms (95 of 100 under 5.3) |
| floating, 1812 x 1320 | 44 ms once | 13.3 ms (95 of 100 under 15.2) |
| floating, while it is dragged | 14.2 ms each time | 2.6 ms |

Bending alone. With UniOS's whole repaint at 1812 x 2000, dragging the floating keyboard took 46 to 68 ms per picture.
No phone has been measured. A film at 30 pictures per second leaves 33 ms.

## On Android

| Content | What is possible |
|---|---|
| UniOS's own screens | bent by the code above, on the processor |
| Android views inside a UniOS window (IntelliJ and others) | Android 13 and newer: `RenderEffect.createRuntimeShaderEffect` runs `KeyboardLens.SHADER` over a view and its children on the graphics chip. A `SurfaceView` in it (many films) is a separate surface and is not reached; a `TextureView` is |
| Other companies' apps | Android gives an ordinary app no live picture of them without asking. Screen capture (MediaProjection) asks for consent each session, and protected films stay black. An accessibility service may take a picture of a window at most once in 333 ms, too slow for a film. Running them inside UniOS's own virtual display needs system permissions |

An Android keyboard can always stop an app from being resized and take touches only on its keys
(`InputMethodService.onComputeInsets`: content and visible insets, touchable region). The gap then shows the app's own,
unbent content, and touches there reach the app.

## Checks

    luajit tools/corridor/lens_test.lua                there and back again, area, seams (1,162 checks)
    luajit tools/corridor/flowaround_test.lua          1,802 checks
    luajit tools/corridor/overlap_test.lua             1,503 checks
    luajit tools/corridor/functioncases_test.lua       the examples of the saved functions
    KOTLINC=... CANVASKIT=... tools/keyboardLens/check.sh    JavaScript, Kotlin and the shader against the Lua answers
    KO_RUN=... tools/windowTests/run.sh keyboardLens   the running program: picture, touch, dialog, dragging

The shader is compiled and compared with Skia's own compiler on a computer, not on Android.
