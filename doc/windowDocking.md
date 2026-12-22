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

Side docks that would leave the centre too narrow become drawers over it, one at a time; a tap beside a drawer closes it.

## Code

- `frontend/apps/kos/docklayout.lua`: the geometry, pure (`tests/kos/docktest.lua`).
- `frontend/apps/kos/workspace.lua`: the windows, drags, stripes and menus.
- `frontend/apps/kos/windows.lua`: `Windows.place(win, "float"|"left"|"right"|"bottom"|"tile")`, `Windows.raise`,
  `Windows.minimize`, `Windows.isActive`. `win._minimized` is true for anything not on the screen.
- `AppRegistry:launch(app, { split = { place = "left" } })` opens an app in a place.
- `apps/kos/listwindow.lua`: a list, buttons or a text as an ordinary window, for apps whose main screen was a Menu or dialog.
- `apps/kos/fileswindow.lua`: Files in a window. The full-screen file browser is the bottom of the window stack and stays there;
  Files opens as a window when it is launched into a place, has a remembered place, or docked or floating windows are in front.
- Not dockable: open books and the Text editor.
- The keyboard: `Workspace:setKeyboardSlot("bottom"|"left"|"right"|nil)` through `apps/kos/kbdplace.lua`. On a side it
  sits under the window docked there; with that dock closed, along the bottom.

Settings: `kos_place_<app id>` (last place, as shares of the screen), `kos_dock_sizes`, `kos_keyboard_slot`,
`kos_open_in_layout` (an app opened while docked or floating windows are in front joins them; default on).
