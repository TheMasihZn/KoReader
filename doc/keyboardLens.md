# Content under a keyboard stays visible

What a keyboard covers is bent into the space the keyboard leaves free. The program under it draws its full, unbent
picture and never learns of it. Touches, mouse and stick go through the same mapping, backwards.

| Keyboard | What happens |
|---|---|
| docked | nothing; the program has its own room |
| split | the covered band alone goes into the gap, straight and small (mapping 2). Nothing above the keyboard changes; the pointer glides over |
| split, `place.smooth` | not used by UniOS since 2026-12-26: the picture narrows above the keyboard and runs into the gap without a break (mapping 1) |
| transparent (`place.see_through`) | nothing is bent or squeezed; what is under the keyboard is seen through it |
| two halves moved apart (`mode = "apart"`, `halves`) | each row they cover stands beside them, straight and narrower, in the same row (`Lens.rows`); every other row stays as it is. In their first places: as in split. With `place.smooth`: mapping 4 |
| floating, reach | what is covered stands small and straight beside the keyboard, each row in its own row (`Lens.beside`); with the setting keyboard_lens_bent the content bends around it, like light around a black hole |
| a window that says `flows_around = true` | not bent; it lays its text and items out around the keyboard |

The switch is in the keyboard menu, "Show what the keyboard covers" (setting `keyboard_lens`, off by default since 2026-12-30:
only a blur behind the keys, functions/keyboardBlur.function). Since 2027-01-01 the free places are transparent and the keys blurred in
any case; switched on, the small picture lies over those free places. `LensView.takes(rect)` and `take(copy)`: a window under the keyboard
that changed is shown without painting any other window.

## Mapping 1: a bridge into the gap (option `smooth`)

masih, 2026-12-26, after trying it: text above the keyboard must not slant, and nothing else on the screen may change. So mapping 2 is the default again.

masih, 2026-12-23: the pointer's motion must not break off when it passes from the upper screen into the gap, like an object in an
Einstein-Rosen bridge; everything differentiable, written as formulas, with smooth edges, giving up exactness where needed.

B is the top of the keyboard, y0 < y1 < B < y2. c(p) = (1 - cos pi p) / 2 is a smooth step.

    source -> screen   t  = sy  (or y0 + s / (1 + q s), s = sy - y0, when keys fill the end of the gap)
                       xi = c((t - y1) / (y2 - y1))
                       x  = left(xi) + v (right(xi) - left(xi))      v: the lens of two masses, below; the sides move from the screen's edge to the gap's
                       y  = t + e(x) c((t - y0) / (y1 - y0))         fills what the narrowing left free above the keys
    screen -> source   p + g c(p) = w, solved like Kepler's equation M = E - e sin E; the rest directly

*Two masses (masih, 2026-12-26: compress it like the floating keyboard does, but all into the middle).* One mass stands behind each half, at the
same distance b on both sides of the middle. Einstein's lens for them is s = d + E^2 (1 / (b - d) - 1 / (b + d)), d the
distance from the middle as seen, s the same in the program. With p = d / half the free width, z = the band's width / the free width, K = b^2 = 1.8 and the
strength chosen so that edge meets edge:

    s = p / z + (1 - 1 / z) p (K - 1) / (K - p^2)          p, s = -1..1

So the middle of the gap is open and the picture is dense beside the keys. It rises everywhere, and for z = 1 (above the keyboard) nothing is bent.
Halves of unequal width: the middle m = l / (l + r) of the width, each side with its own half.

*One-to-one.* Two steps, each in one direction only: x rises with s at fixed t; y rises with t at fixed x, because e(x) >= 0 and c rises.
*Differentiable.* c has slope 0 at both ends, so nothing breaks at y0, y1, B or y2. e(x) is rounded at its two ends.
*Nothing empty.* The side passes column x at t = b(x). e(x) >= B - b(x), so its picture reaches the keyboard.
*What it costs.* About 1 place in 1,000 lies behind the keyboard's corners, and a strip above the keyboard
is bent too (at most 0.7 of the width of one half, less when a dialog stands there). It is a bridge in how it behaves; the profile is a cosine, not a solution of
Einstein's equations. The lens of mapping 3 is Einstein's.

## Mapping 2: a gap of any shape

C is the covered band. For a row y of the gap, L(y) is its free length, A(y) the free area above it, A the whole free area.

    screen -> source   u = (free length left of x) / L(y)     v = A(y) / A      source = (C.x + u C.w, C.y + v C.h)
    source -> screen   y: the row where A(y) = v A            x: the place in it with u L(y) to its left

*Why nothing is lost.* A grows by L(y) per row, so v never falls and rises wherever a row has room; within a row u rises
with x. So each source place has exactly one screen place. The area changes by (du/dx)(dv/dy) = (1 / L)(L / A), the
constant 1 / A: every part of the covered picture gets the same share of the gap. (Knothe-Rosenblatt map between two
even distributions.)

Two free pieces beside each other, or rows without room, need nothing special.

## Mapping 3: around a floating keyboard

K is the keyboard, O a wider rectangle around it (0.6 of its size on each side, cut at the screen and at a dialog that
must stay straight). All of O's picture goes into the ring between K and O.

    pole on each axis    c = K.lo + K.size l / (l + r)        l, r: room between K and O on the two sides
    size of a place      |(X, Y)| = (X^12 + Y^12)^(1/12), X and Y as shares of the way from c to O's edge
    on a ray from c      rho = |(X, Y)| (1 = the rim),  a = edge of K,  k = a^2 / (1 - a)^2
    screen -> source     s = rho - k (1 - rho)^2 / rho
    source -> screen     rho = 2k / (2k - s + sqrt(s^2 + 4k (1 - s)))

*Where it comes from.* Einstein's point lens is s = rho - a^2 / rho, with a the Einstein ring. The factor
(1 - rho)^2 / (1 - a)^2 fades it out towards the edge of O. The ring is laid exactly on the edge of the keyboard.

*Why it has an exact inverse.* s(a) = 0, s(1) = 1, s'(1) = 1 and s' = 1 + k (1 / rho^2 - 1) >= 1 for rho <= 1. So s rises
all the way and no two places share a picture; at the edge of O place and slope match, so there is no seam. Multiplying
by rho gives (1 - k) rho^2 + (2k - s) rho - k = 0; its root between a and 1, written without a division by 1 - k (which can
be 0), is the formula above.

*Why the 12.* With max(X, Y), a plain rectangle, the picture has a crease along the diagonals. The norm rounds the corners of the rim
and of the ring, so place and slope are continuous everywhere outside the pole. Under 1 percent of the places go behind the
keyboard's corners.

*Through the centre.* The pole is seen all around the keyboard, as the Einstein ring. A pointer that crosses it comes out on the other
side. `Lens.glide` (a critically damped spring, exact for any frame time) carries it over with its speed kept.

*The pole* keeps its place when K is scaled up to O, so a keyboard at the edge of the screen has its pole on that edge.
A keyboard as wide as O is bent around on the other axis only.

## Mapping 4: halves that stand apart

`Lens.pair`: the line half way between the two halves parts the screen; each half is mapping 3 with its reach cut at that line. The two never
mix, so the inverse stays exact, and at the line nothing has moved. Halves that lie on each other give no map.

## Mapping 5: joined to the page by a strip of n pixels

masih, 2026-12-26: "there is one pixel, the border between the projection and the picture that is not projected, and those pixels don't connect. I want
to project only that band of n pixel rows, not bend everything."

`Lens.strip(band, mouth, n, mode)`. The keyboard gives up its uppermost n rows (`place.seam`). In them, and nowhere else, the picture narrows from the page's width W to
the gap's width w; below them it is straight. y counts from the top of the band, a = w / W:

    width(y) = W - (W - w) c(y / n)                  c(p) = (1 - cos pi p) / 2, 1 from p = 1 on
    fill     s(y) = y / (1 - q y),  q = 1 / mouth.h - 1 / band.h     (= y when nothing else stands in the gap)
    same     s(y) = integral of W / width = 2 n / (pi sqrt a) atan(sqrt a tan(pi y / 2n))   for y < n,   n / sqrt a + (y - n) / a from there on
    next     as same, and the program's picture goes on below the band until the gap is full

width(0) = W and s(0) = 0: the page's last row and the projection's first row are the same row, so nothing jumps, neither the picture nor the pointer.
width and s rise or fall all the way and are differentiable, so the inverse is exact: y = 2n / pi atan(tan(pi sqrt(a) s / 2n) / sqrt a).
In same and next each place keeps its proportions, also inside the strip.

*Endless text (next).* As in Visual Studio Code: what will scroll up stands small in the gap, comes up through the strip and gets its real size on the page. A gap
0.3 of the width shows 3.3 times its own height. The program must draw that far down (`map.source.h`). In UniOS no program does yet, only the demo page.

## The standard: filling wasted space

masih, 2026-12-26: a standard for every wasted piece of screen, used at the right time, not thrown away. For any free shape on any screen, in this order:

1. Real controls: more keys (copy, paste, Ctrl+C, Ctrl+V), the touchpad. They say what they cover (`covers()`).
2. What the thing beside the space hides: `Lens.gap` for any shape, `Lens.strip` when the space is open towards the page, `Lens.rows` for things that stand anywhere.
3. What comes next in endless content: `Lens.strip` with "next".
4. Nothing: leave it empty and transparent.

Text stays straight (gap, strip, rows). The bending lenses (hole, bridge, pair) are kept for pictures; they are chosen with `smooth`.
A transparent keyboard needs none of this.

## The pointer's speed

The pointer keeps its speed in the program's place, so where space is denser it is seen slower by itself, and it needs the
time the real distance takes. Where the picture is stretched it would be seen faster; `Lens.pace` gives the share of its speed it keeps there.
t = stretch - 1 in the direction it moves:

    t <= 0: 1        0 < t < 1: 1 - 1.25 t^2 + 0.75 t^3        t >= 1: 1 / (1 + t)

Differentiable, and it is never seen faster than about 1.2 times its normal speed. Multiply each small step by it.

## The code

| File | What |
|---|---|
| `frontend/apps/kos/lens.lua` | all mappings, pure arithmetic |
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
- A stick or mouse multiplies its step by `Lens.pace(map, x, y, dx, dy)`. Take it anew every quarter pixel of the step: in the strip it changes within a few pixels.
- `KbdPlace.keyRects(place)`: the parts of the screen that keys fill.

## Measured (computer without a graphics chip, 2026-12-23)

| | prepare | each picture |
|---|---|---|
| split, 1812 x 1093 | 35 ms once | 4.5 ms (95 of 100 under 6.1) |
| floating, 1812 x 1100 | 37 ms once | 9.4 ms (95 of 100 under 10.0) |

Bending alone. With UniOS's whole repaint at 1812 x 2000, dragging the floating keyboard took 36 to 42 ms per picture.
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

    luajit tools/corridor/lens_test.lua                there and back again, area, no jump, no crease (1,370 checks)
    luajit tools/corridor/flowaround_test.lua          1,802 checks
    luajit tools/corridor/overlap_test.lua             1,503 checks
    luajit tools/corridor/functioncases_test.lua       the examples of the saved functions
    KOTLINC=... CANVASKIT=... tools/keyboardLens/check.sh    JavaScript, Kotlin and the shader against the Lua answers
    KO_RUN=... tools/windowTests/run.sh keyboardLens   the running program: picture, touch, dialog, dragging

The shader is compiled and compared with Skia's own compiler on a computer, not on Android.
