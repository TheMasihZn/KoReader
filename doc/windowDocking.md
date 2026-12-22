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
| ☰ in the title bar | Dock left / bottom / right, Float, In the centre, Maximize, Hide, Close, Keyboard place |

| Pull three fingers together or apart on a window | it gets smaller or larger; one that filled its place floats |

A side dock that would leave the centre too narrow goes under the centre. Only without height for that either does it
become a drawer over the centre; a tap beside a drawer closes it.

Nothing continues under a docked window. A book, the classic file browser or a full-screen app behind the docks gets the
space they leave, and a book opened from docked windows opens beside them. Content taller than its window scrolls.
After unfolding the phone or changing the window's size, floating windows keep their share of the screen.

The window list (hold Home, or ☰ > All windows…) also has: Gather all windows into one screen, Spread all windows out,
the desktops (tap to switch, hold to close), New desktop, and whether apps open full screen or in a window.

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
- `apps/kos/threefinger.lua`: three-finger resizing, before the gesture detector.
- `Windows.workArea()` and the event `WorkAreaChanged(Geom)`: the space the stripes and open docks leave.
- `Windows.desktops()`, `switchDesktop(n)`, `newDesktop()`, `closeDesktop(n)`, `moveToDesktop(win, n)`, `gatherAll()`, `spreadAll()`.
- `apps/kos/fileswindow.lua`: Files in a window. The full-screen file browser is the bottom of the window stack and stays there;
  Files opens as a window when it is launched into a place, has a remembered place, or docked or floating windows are in front.
- Not a window of its own yet: open books (they go beside the docks) and the Text editor.
- The keyboard: `Workspace:setKeyboardSlot("bottom"|"left"|"right"|nil)` through `apps/kos/kbdplace.lua`. On a side it
  sits under the window docked there; with that dock closed, along the bottom.

Settings: `kos_place_<app id>` (last place, as shares of the screen), `kos_dock_sizes`, `kos_keyboard_slot`,
`kos_open_in_layout` (an app opened while docked or floating windows are in front joins them; default on).
`kos_open_as` ("full" or "window").
