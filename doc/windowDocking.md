# Docking and floating windows

Every app opened with `AppWindow:open` can be full screen, in the centre beside others, docked left, right or
bottom, or floating. The app itself changes nothing.

| Do this | It happens |
|---|---|
| Drag a title bar down from full screen | the window floats under the finger |
| Drop it on the left, right or bottom edge | it docks there and gets a button on that edge's stripe |
| Drop it on the top edge | it is maximised |
| Drag a docked window onto a centre window | it joins the centre on that side |
| Tap a stripe button / hold it | show or hide the window / its menu |
| Drag the gap beside a dock | the dock gets wider or narrower (kept) |
| Drag an edge or lower corner of a floating window | it is resized |
| Tap Close | the program leaves UniOS and waits, still running, in Android's recents; it opens again as it was |
| Hold a closed program in the window list | ends it |
| ☰ in the title bar | Dock left / bottom / right, Float, In the centre, Maximize, Hide, Close, Keyboard place |
| Pull three fingers together or apart on a window | it gets smaller or larger; one that filled its place floats |

A side dock that would leave the centre too narrow goes under the centre. Only without height for that either does it
become a drawer over the centre; a tap beside a drawer closes it.

Nothing continues under a docked window. A book, the classic file browser or a full-screen app behind the docks gets the
space they leave, and a book opened from docked windows opens beside them. Content taller than its window scrolls.
After unfolding the phone or changing the window's size, floating windows keep their share of the screen.

The window list (hold Home, or ☰ > All windows…) also has: Gather all windows into one screen, Spread all windows out,
the desktops (tap to switch, hold to close), New desktop, and whether apps open full screen or in a window.

## Opening and closing programs

- A program opens exactly where and as large as its window was when it closed. The first time it gets the smallest window it
  works in (`app.window = { minWidth, minHeight }` in dp, else 320 x 480).
- A new window hides nothing: it takes a share of the largest window of the centre, or the floating windows move and
  shrink to make room. A full-screen app or book becomes a piece of the layout and gets the whole screen back when it is
  alone again. Setting `kos_make_room`, on at first.
- Close puts the program away (`apps/kos/closedwindows.lua`, `functions/closeKeepsProgram.function`). At most 5 wait with all they
  hold in memory; an older one starts anew from its entry. A program with unsaved work is never ended this way.
- A program's dialogs open where its last dialog was closed, once the user moved one (`apps/kos/dialogplace.lua`).

## IntelliJ, Linux programs, web pages

They are windows like all others (`apps/kos/nativewindow.lua`, `functions/nativeWindow.function`): the launcher lays the
Android screen over the window's content and cuts it out where something covers it. IntelliJ, its touchpad and All apps are on
Home; what you start in All apps opens as a window too. Android lets no app put other makers' programs inside its own
windows: those open in Android's small movable window where the phone has one, otherwise beside UniOS in split screen.

## While you drag

The window's picture follows the finger; the windows below are not painted again until you let go. Over an edge or another
window the shape glides to the place where the window would land. Frames that come too late are skipped. On e-ink the shape
is an outline. A drag starts after 8 dp, also when the finger rested on the bar first.
S Pen mode (Quick settings, off at first): the pen leaves a trail until you lift it. On Android a finger leaves none.
Code: `apps/kos/dragshape.lua`, how it works: `functions/dragShape.function`, test: `tools/windowTests/run.sh drag`.

## Books and the Text editor

- An open book goes into a window when you hold its row in the window list, pull three fingers together on it, or use the
  gesture action "Book in a window / on the whole screen". From then on it floats, docks and splits like every other
  window, and the next book opens there too. Maximize gives it the whole screen again, without a bar.
- The Text editor always opens in a window, one for each file. Opening an open file brings its window to the front.
- One book can be open at a time. A book and the Text editor can't be part of a saved pair. A menu that a book has open
  stays where it was when its window is moved.

## Code

- `frontend/apps/kos/docklayout.lua`: the geometry, pure (`tests/kos/docktest.lua`).
- `frontend/apps/kos/workspace.lua`: the windows, drags, stripes and menus.
- `frontend/apps/kos/windows.lua`: `Windows.place(win, "float"|"left"|"right"|"bottom"|"tile")`, `Windows.raise`,
  `Windows.minimize`, `Windows.isActive`. `win._minimized` is true for anything not on the screen.
- `AppRegistry:launch(app, { split = { place = "left" } })` opens an app in a place.
- `apps/kos/listwindow.lua`: a list, buttons or a text as an ordinary window, for apps whose main screen was a Menu or dialog.
- `apps/kos/windowcontent.lua`: builds an app's content for a size; scrolls what is too tall.
- `apps/kos/resources.lua`: variants by width, height, orientation, DPI, language and region. In `build`:
  `Resources.pick({ { 1 }, { 2, width = "medium" }, { 3, width = "expanded" } }, window.config)`.
- `apps/kos/subscreen.lua`: gives a widget a part of the screen as its whole screen (books behind docks).
- `apps/kos/guestwindow.lua`: a full-screen widget (the reader, the editor's dialog) in a window, while it stays in
  UIManager's stack. `GuestWindow.open(widget, { app, title, target, close })`, `GuestWindow.placeBook(place)`,
  `GuestWindow.book()`, `GuestWindow.bookFullScreen()`. How it works: `functions/guestWindow.function`.
- `apps/kos/threefinger.lua`: three-finger resizing, before the gesture detector.
- `Windows.workArea()` and the event `WorkAreaChanged(Geom)`: the space the stripes and open docks leave.
- `Windows.desktops()`, `switchDesktop(n)`, `newDesktop()`, `closeDesktop(n)`, `moveToDesktop(win, n)`, `gatherAll()`, `spreadAll()`.
- `apps/kos/fileswindow.lua`: Files in a window. The full-screen file browser is the bottom of the window stack and stays there;
  Files opens as a window when it is launched into a place, has a remembered place, or docked or floating windows are in front.
- The keyboard: `Workspace:setKeyboardSlot("bottom"|"left"|"right"|nil)` through `apps/kos/kbdplace.lua`. On a side it
  sits under the window docked there; with that dock closed, along the bottom.

Settings: `kos_place_<app id>` (last place, as shares of the screen), `kos_dock_sizes`, `kos_keyboard_slot`,
`kos_open_in_layout` (an app opened while docked or floating windows are in front joins them; default on).
`kos_open_as` ("full" or "window"), `kos_place_book` (a table: books open in a window).

## Full screen with zoom

The button with the four corners is on every window's bar. The program fills the whole screen above the taskbar and lies
on a blue board like a blueprint:

- Two fingers zoom, from 25% to 800%, and move it. One finger moves it when it is zoomed.
- Taps go to the program, where you see them. To drag something inside a zoomed program, hold it first, then drag.
- The bar has 100%, smaller, larger, back and close. Back leaves the full screen.
- Content that is longer than the window lies on the board in one piece.
- Works for programs of UniOS, the open book (menu of the window list, or gesture action "Full screen with zoom"), and for
  IntelliJ, Linux programs and web pages. Those stay sharp; UniOS's own windows get softer above 100%.

Code: `apps/kos/blueprint.lua`, `Windows.fullView(win)`; how it works: `functions/blueprint.function`.

## Windows on another system

Program "Windows elsewhere" (off at first): programs run here, and each window is a real one of the computer that looks, or that
computer shows this whole screen as one monitor.

- The device listens on 127.0.0.1:7304 only. With a cable: `adb forward tcp:7304 tcp:7304`, then open the address the program shows.
- The page opens windows of the browser. `uniosWindows.jar` (on the page, needs Java 11) makes windows of the system:
  `java -jar uniosWindows.jar "<address>" [--app music] [--monitor] [--zoom 1.5]`.
- Not as windows: a book (one can be open; use one monitor) and what Android draws itself (IntelliJ, QTodo, All apps, web pages).

Code: `apps/kos/hostscreen.lua`, `apps/kos/hostserver.lua`, `tools/hostViewer`; how it works: `functions/hostWindows.function`.
A program installed from a .zip goes to all Qs: `apps/kos/everywhere.lua`, `functions/installEverywhere.function`.
Test: `tools/windowTests/run.sh hostwindows`.

## A UniOS inside a window

Program "Corridor": a window with a UniOS of its own in it, with its own Home, taskbar, windows and ALM line, and your settings.
Corridors can lie in corridors. In the menu of Home (hold an empty place): "Open each program in a corridor of its own".
Only the mother has the open book, the keyboard and Android's screens (IntelliJ, QTodo, All apps, web pages).

Code: `apps/kos/corridor.lua`; how it works: `functions/corridors.function`. Test: `tools/windowTests/run.sh corridor`.

Each such window is a sandbox: a second UniOS in the same program, loaded from `Q/koreader/source`, with memory, errors and files of
its own. It starts with your settings; what is changed in it stays in `Q/koreader/corridors/<name>/`. No APK is needed. Android's own
apps can't run in it; for them there is the Sandbox. There is one of each device (screen, microphone, light, network services): the
mother has it and passes it on. A crash in C code ends all of them.

Code: `apps/kos/corridorown.lua`, `corridorinner.lua`; `functions/corridorOwn.function`. Test: `tools/windowTests/run.sh corridorown`.

## The window bar

The bar with the title and the buttons lies at the bottom of every window, in reach of the thumb, and is what you drag to
move the window (setting `kos_win_controls`: "bottom" or "top"). From its left end to the right, as far as they apply:

| Button | What it does |
|---|---|
| Pair | beside another window: puts both apps on Home as one entry that opens them together; again: removes it |
| Opacity | floating windows: 100%, 75%, 50% |
| Rotate, Swap | in a split: side by side or stacked; the two windows change places |
| Split | shares the centre with other windows, or asks for a second app; again: this window alone |
| Float / dock | floats the window; a floating one docks where it was docked last, else at the nearer side |
| Full screen | the whole screen, with zoom: see "Full screen with zoom" |
| Close | puts the program away, see above |

A narrow window shows the ones that fit; ☰ has them all. Drag the bar up first to dock at the bottom of the screen: a
window picked up right at the bottom edge doesn't dock there until the finger has been elsewhere.
With the bar at the bottom, a floating window is resized from its upper corners (the mark is at the upper right), its
sides, and just below its lower edge.

Code: `Windows.barOptions(win, opts)` gives the bar its callbacks; pairs are in `kos_app_pairs`, opacity in `kos_place_<app id>`.

Tests: `tests/kos/docktest.lua`, `tests/kos/windowlayouttest.lua`, and `tools/windowTests/run.sh`, which runs UniOS without a
screen at three sizes.
