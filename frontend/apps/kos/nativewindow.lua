-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Android screens (IntelliJ, programs, web pages) as ordinary UniOS windows.

There is one window manager, apps/kos/workspace.lua, with one set of features: float, dock, tile, desktops, window
bar, taskbar. A native window is a window of it like any other. Only its content is not drawn here: the launcher
(system/NativeWindows.kt) lays the Android screen exactly over the content area, and leaves out what something of
UniOS covers. After every repaint this module works out where that is and tells the launcher, if it changed.

    NativeWindow.available()                     false on other devices and in older APKs
    NativeWindow.open{ app = {id, title, …},     what AppRegistry knows of it
        title, component = "dev.apkintellij.MainActivity",
        action, data, extras = {name = text | boolean | whole number},
        single = true,                           bring its window to the front when it is open already
        fresh = true }                           and start its content anew
        → window (AppWindow or pane), or nil when it can't be opened here

    NativeWindow.program(id)                     a program that a screen of ours opened (a Linux program, a web page): the
        launcher sends what it needs, and UniOS keeps that (setting kos_native_programs), so that it opens again
        from Android's recents and from the taskbar

Works for screens of this APK only. Android lets no ordinary app put the screens of other apps into its windows.

`plan` and `parseEvents` are pure (tests/kos/nativewindowtest.lua); the geometry is DockLayout.visible.
]]

local NativeWindow = {}

---------------------------------------------------------------- pure

local function box(r) return string.format("%d,%d,%d,%d", r.x, r.y, r.w, r.h) end

local function meet(a, b)
    local x, y = math.max(a.x, b.x), math.max(a.y, b.y)
    local w, h = math.min(a.x + a.w, b.x + b.w) - x, math.min(a.y + a.h, b.y + b.h) - y
    if w > 0 and h > 0 then return { x = x, y = y, w = w, h = h } end
end

--- What a keyboard covers of a window, seen in the free room of the keyboard: { {d = place on the screen, s = where that is
-- in the window's own picture}, … }. cells: Lens.cells. below: what lies over the window but under the keyboard; it hides
-- parts of the picture. above: what lies over the keyboard; it hides places of the screen.
function NativeWindow.moved(rect, cells, below, above)
    local DockLayout = require("apps/kos/docklayout")
    local out = {}
    for _, part in ipairs(DockLayout.visible(rect, below)) do
        for _, c in ipairs(cells) do
            local s = meet(part, c.s)
            if s then
                local fx, fy = c.d.w / c.s.w, c.d.h / c.s.h
                local d = { x = c.d.x + (s.x - c.s.x) * fx, y = c.d.y + (s.y - c.s.y) * fy, w = s.w * fx, h = s.h * fy }
                local hidden = false
                for _, a in ipairs(above) do hidden = hidden or meet(a, d) ~= nil end
                for _, q in ipairs(hidden and DockLayout.visible(d, above) or { d }) do
                    out[#out + 1] = { d = q, s = { x = s.x + (q.x - d.x) / fx, y = s.y + (q.y - d.y) / fy, w = q.w / fx, h = q.h / fy } }
                end
            end
        end
    end
    return out
end

--- Text for the launcher. `items`, the lowest first: { id, rect, covers = {rect…}, touch, focus, opacity, moved, board }.
-- board (Blueprint.flag): the screen can be zoomed; it goes with the flags.
-- moved (NativeWindow.moved) goes at the end, only where there is something: "place on the screen,place in the picture|…".
-- A window with nothing visible is left out: the launcher hides what isn't named.
function NativeWindow.plan(items)
    local DockLayout = require("apps/kos/docklayout")
    local lines = {}
    for _, it in ipairs(items) do
        local parts = {}
        for i, p in ipairs(DockLayout.visible(it.rect, it.covers or {})) do parts[i] = box(p) end
        local moved = {}
        for i, m in ipairs(it.moved or {}) do
            moved[i] = string.format("%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f", m.d.x, m.d.y, m.d.w, m.d.h, m.s.x, m.s.y, m.s.w, m.s.h)
        end
        if #parts + #moved > 0 then
            lines[#lines + 1] = table.concat({ it.id, box(it.rect), (it.touch and "t" or "") .. (it.focus and "f" or "") .. (it.board or ""),
                string.format("%d", math.floor((it.opacity or 1) * 100 + 0.5)), table.concat(parts, "|"),
                #moved > 0 and table.concat(moved, "|") or nil }, ";")
        end
    end
    return table.concat(lines, "\n")
end

--- "id\tevent\ttext" lines → { {id, name, text}, … }
function NativeWindow.parseEvents(s)
    local out = {}
    for line in (s or ""):gmatch("[^\n]+") do
        local id, name, text = line:match("^([^\t]+)\t([^\t]+)\t?(.*)$")
        if id then out[#out + 1] = { id = id, name = name, text = text } end
    end
    return out
end

---------------------------------------------------------------- on the device

local call          -- call(name, text or nil) → string or nil: the launcher's method (device.lua)
local open = {}     -- id → { id, app, win, view }
local started = 0
local sent = ""     -- the last plan
local over_all      -- something drawn over everything without a repaint
local hooked
local zooms         -- the launcher can show a screen as a blueprint ("1 moved zoom", bases after 89)
local draws_moved   -- the launcher can show a part of a screen in another place ("1 moved", bases after 86)

function NativeWindow.attach(caller)
    local state = caller("nativeState")
    call = type(state) == "string" and state:match("^1") and caller or nil
    draws_moved = call and state:match("moved") ~= nil
    zooms = call and state:match("zoom") ~= nil
    return call ~= nil
end

function NativeWindow.available() return call ~= nil end

--- For other modules that talk with the launcher: does it know this word ("widgets"), and one of its methods.
function NativeWindow.has(word) return call ~= nil and call("nativeState"):find(word, 1, true) ~= nil end
function NativeWindow.call(name, text) return call and call(name, text) end

local function windowOf(n) return n.win and (n.win.moved_to or n.win) end

--- The open window of an app, or nil.
function NativeWindow.find(app_id)
    for _, n in pairs(open) do
        if n.app and n.app.id == app_id then return windowOf(n), n end
    end
end

--- The launcher's name for what a window holds, or nil.
function NativeWindow.idOf(win)
    for id, n in pairs(open) do if windowOf(n) == win then return id end end
end

--- Can the launcher zoom what is in a window (apps/kos/blueprint.lua)?
function NativeWindow.zooms() return zooms == true end

-- What a widget of the window stack covers on the screen.
local function coverOf(widget)
    local Screen = require("device").screen
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    if widget.card then return widget.card end -- the Start menu says it itself
    if widget.movable and widget.movable.dimen then return widget.movable.dimen end
    local w, depth = widget, 0
    -- Dialogs are as large as the screen for touches; the box they paint is their only child, or its child…
    while w and depth < 6 do
        local d = w.dimen
        if d and d.w and d.h and d.x and (d.w < sw or d.h < sh) then return d end
        if w[2] or type(w[1]) ~= "table" then break end
        w, depth = w[1], depth + 1
    end
    return { x = 0, y = 0, w = sw, h = sh }
end

-- What UniOS's keyboard covers: its keys and what lies between its halves, or all of its place when its free room shows
-- what is under it. (Its own dimen counts from its corner, not from the screen's.)
local function keyboardBoxes(widget)
    local KbdPlace = require("apps/kos/kbdplace")
    local place = KbdPlace.get()
    if KbdPlace.keyboard ~= widget or not (place.visible and place.rect) then return { coverOf(widget) } end
    local LensView = require("apps/kos/lensview")
    if widget.glass then -- where no key is, one sees and touches what lies under it
        local cells = require("apps/kos/keyblur").cells(widget)
        if LensView.bent and LensView.active() then cells[#cells + 1] = LensView.active().bounds end
        return cells
    end
    local out = LensView.bent and {} or KbdPlace.keyRects(place)
    if #out == 0 then return { place.rect } end
    local pad = widget.gap_widget
    if pad and place.gap then
        for _, r in ipairs(pad.covers and pad:covers() or { place.gap }) do out[#out + 1] = r end
    end
    return out
end

local function covers(list, from, to)
    local out = {}
    for i = from, to or #list do
        for _, r in ipairs(list[i].boxes) do out[#out + 1] = r end
    end
    return out
end

-- Everything painted over the panes of the workspace while the user drags something.
local function dragBoxes(ws)
    local out = {}
    if ws.move then
        if ws.move.edge then out[1] = ws:_edgePreview(ws.move.edge)
        elseif ws.move.target and ws.move.target.dimen then out[1] = ws.move.target.dimen end
    end
    if ws.sizing and ws.sizing.outline then
        local r, t = ws.sizing.outline, require("ui/size").border.thick * 2
        out[#out + 1] = { x = r.x, y = r.y, w = r.w, h = t }
        out[#out + 1] = { x = r.x, y = r.y + r.h - t, w = r.w, h = t }
        out[#out + 1] = { x = r.x, y = r.y, w = t, h = r.h }
        out[#out + 1] = { x = r.x + r.w - t, y = r.y, w = t, h = r.h }
    end
    if ws.drag then
        local d, p = ws.drag.divider, ws.drag.pos - math.floor(ws.divider_w / 2)
        out[#out + 1] = d.horizontal and { x = p, y = d.rect.y, w = d.rect.w, h = d.rect.h }
            or { x = d.rect.x, y = p, w = d.rect.w, h = d.rect.h }
    end
    return out
end

--- What lies on the screen now, the lowest first: { boxes, native, focus, opacity, grip, dialog }.
function NativeWindow._layers()
    local UIManager = require("ui/uimanager")
    local by_win = {}
    for _, n in pairs(open) do
        local win = windowOf(n)
        if win then by_win[win] = n end
    end
    local stack = UIManager._window_stack
    local first = 1
    for i = #stack, 1, -1 do
        if stack[i].widget.covers_fullscreen then first = i break end
    end
    local layers = {}
    for i = first, #stack do
        local w = stack[i].widget
        if w.allPanes then -- the workspace
            for _, pane in ipairs(w) do
                local low, floats = pane.bar_low, pane.place == "float" and w.maximized ~= pane
                local grip
                if floats and pane.rect then -- the corner that resizes the window stays free
                    local g = require("device").screen:scaleBySize(20)
                    grip = { x = pane.rect.x + pane.rect.w - g, y = low and pane.rect.y or pane.rect.y + pane.rect.h - g, w = g, h = g }
                end
                layers[#layers + 1] = { boxes = { pane.rect }, native = by_win[pane], focus = w.focused == pane,
                    opacity = floats and pane.opacity or 1, grip = grip,
                    board = zooms and w.maximized == pane and pane.blueprint or nil }
            end
            layers[#layers + 1] = { boxes = dragBoxes(w), dragging = w:_dragging() }
        elseif not w._hosted then
            local n = by_win[w]
            local keyboard = w.name == "VirtualKeyboard" or nil
            layers[#layers + 1] = { boxes = keyboard and keyboardBoxes(w) or { coverOf(w) }, native = n, focus = true, keyboard = keyboard,
                -- a menu or a question takes all touches, as over every other window
                dialog = not n and i > first and not w.toast and not keyboard and not w.is_always_active }
        end
    end
    return layers
end

--- Tells the launcher where the native windows are, if that changed.
function NativeWindow.sync()
    if not call or next(open) == nil and sent == "" then return end
    local LensView = require("apps/kos/lensview")
    local layers = NativeWindow._layers()
    local items, dialog_at = {}, 0
    -- The keyboard shows what it covers in its free room (apps/kos/lensview.lua): the same places for Android's screens.
    local cells, keyboard_at
    if draws_moved then
        cells = LensView.bent and require("apps/kos/lens").cells(LensView.active())
    end
    for i, l in ipairs(layers) do
        if l.dialog then dialog_at = i end
        if l.keyboard and cells then keyboard_at = i end
    end
    for i, l in ipairs(layers) do
        local d = l.native and l.native.view and l.native.view.dimen
        if d then
            local over = covers(layers, i + 1)
            if over_all then over[#over + 1] = over_all end
            if l.grip then over[#over + 1] = l.grip end
            local moved
            if keyboard_at and i < keyboard_at then
                local above = covers(layers, keyboard_at + 1)
                if over_all then above[#above + 1] = over_all end
                moved = NativeWindow.moved(d, cells, covers(layers, i + 1, keyboard_at - 1), above)
                over[#over + 1] = LensView.active().bounds -- there the picture has moved
            end
            local top = i > dialog_at
            items[#items + 1] = { id = l.native.id, rect = d, covers = over, touch = top, focus = top and l.focus, opacity = l.opacity, moved = moved,
                board = l.board and require("apps/kos/blueprint").flag(l.board) }
        end
    end
    local text = NativeWindow.plan(items)
    if text == sent then return end
    sent = text
    call("nativePlace", text)
end

--- For what is drawn straight on the screen, without UIManager painting: a shape that follows the finger.
-- `rect`: where it is now, nil when it is gone. Cheap when no native window is open.
function NativeWindow.over(rect)
    over_all = rect and { x = rect.x, y = rect.y, w = rect.w, h = rect.h } or nil
    if next(open) ~= nil then NativeWindow.sync() end
end

local function hook()
    if hooked then return end
    hooked = true
    local UIManager = require("ui/uimanager")
    local repaint = UIManager._repaint
    UIManager._repaint = function(self, ...)
        repaint(self, ...)
        local ok, err = pcall(NativeWindow.sync)
        if not ok then require("logger").warn("NativeWindow:", err) end
    end
end

local function newView(n, width, height)
    local Geom = require("ui/geometry")
    local View = require("ui/widget/widget"):extend{}
    function View:getSize() return self.dimen end
    function View:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        bb:paintRect(x, y, self.dimen.w, self.dimen.h, require("ffi/blitbuffer").COLOR_WHITE)
    end
    n.view = View:new{ dimen = Geom:new{ x = 0, y = 0, w = width, h = height } }
    return n.view
end

local function start(id, o)
    call("nativeOpen", require("apps/kos/qstate").encode{ id = id, component = o.component,
        action = o.action or "", data = o.data or "", extras = next(o.extras or {}) and o.extras or nil })
end

function NativeWindow.open(o)
    if not call then return nil end
    local Windows = require("apps/kos/windows")
    if o.single then
        local win, old = NativeWindow.find(o.app.id)
        if win and o.fresh then -- the same window with a new screen in it
            open[old.id] = nil
            call("nativeClose", old.id)
            started = started + 1
            old.id = old.id:gsub("%.%d+$", "") .. "." .. started
            open[old.id] = old
            start(old.id, o)
        end
        if win and require("apps/kos/closedwindows").entryOf(win) then return require("apps/kos/closedwindows").bring(o.app.id) end
        if win then Windows.raise(win) return win end
    end
    hook()
    started = started + 1
    local n = { id = (o.app and o.app.id or "native"):gsub("[^%w%.%-]", "-") .. "." .. started, app = o.app }
    open[n.id] = n
    local before = Windows.launching_app
    Windows.launching_app = o.app or before
    local ok, win = pcall(function()
        return require("apps/kos/appwindow"):open{
            title = o.title or o.app.title,
            build = function(_, width, height) return newView(n, width, height) end,
            on_close = function()
                if not open[n.id] then return end
                open[n.id] = nil
                call("nativeClose", n.id)
            end,
        }
    end)
    Windows.launching_app = before
    if not ok then open[n.id] = nil error(win) end
    n.win = win
    start(n.id, o)
    return win
end

---------------------------------------------------------------- programs our own screens open

local MAX_PROGRAMS = 40

--- The app of a program that was opened before, for AppRegistry:launch, or nil.
function NativeWindow.program(id)
    local spec = (G_reader_settings:readSetting("kos_native_programs") or {})[id]
    if not spec then return nil end
    local icon = spec.icon ~= "" and spec.icon or nil
    local app = { id = id, title = spec.title, single = true, windowed = true, tap_only = true, no_pair = true }
    if not (icon and io.open(icon, "rb")) then icon = require("apps/kos/appicons").app({ id = id:gsub("[^%w%.%-]", "-") }) end
    app.icon_args = { file = icon }
    app.wrapper_launch = function()
        NativeWindow.open{ app = app, single = true, fresh = spec.fresh, component = spec.component, action = spec.action,
            data = spec.data, extras = spec.extras }
        spec.fresh = nil
    end
    return app
end

local function openProgram(text)
    local spec = require("apps/kos/qstate").decode(text)
    if type(spec) ~= "table" or not spec.id then return end
    if spec.component == "dev.apkintellij.MainActivity" or spec.component == "zn.masih.apps.AppsActivity" then
        local AppRegistry = require("apps/kos/appregistry")
        NativeWindow.asked = spec.extras -- what it shall open, when it starts only now
        AppRegistry:launch(AppRegistry.app(spec.component:match("^dev") and "intellij" or "allapps"))
        NativeWindow.asked = nil
        return
    end
    local all, ids = G_reader_settings:readSetting("kos_native_programs") or {}, {}
    spec.at = os.time()
    all[spec.id] = spec
    for id in pairs(all) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return (all[a].at or 0) > (all[b].at or 0) end)
    for i = MAX_PROGRAMS + 1, #ids do all[ids[i]] = nil end
    G_reader_settings:saveSetting("kos_native_programs", all)
    if spec.fresh then require("apps/kos/closedwindows").bring(spec.id) end -- its window is used again
    require("apps/kos/appregistry"):launch(NativeWindow.program(spec.id))
    spec.fresh = nil
end

---------------------------------------------------------------- what the user does inside

local handlers = {}

function handlers.closed(n)
    open[n.id] = nil -- it is gone already: on_close has nothing to tell the launcher
    local win = windowOf(n)
    if not win then return end
    local Closed = require("apps/kos/closedwindows")
    local away = Closed.entryOf(win)
    if away then Closed.drop(away) else win:close(true) end
end

function handlers.failed(n, text)
    handlers.closed(n)
    require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
        text = require("ffi/util").template(require("gettext")("Could not open %1:\n%2"), n.app and n.app.title or n.id, text),
        icon = "notice-warning",
    })
end

function handlers.title(n, text)
    local win = windowOf(n)
    -- the names of UniOS's own apps stay; a page's own title belongs on its bar
    if n.app and n.app.tap_only and win.setTitle and text ~= win.title then win:setTitle(text) end
end

function handlers.focus(n)
    local win = windowOf(n)
    if win.workspace then win.workspace:_focus(win) end
end

-- Zoomed by the user's fingers: "1.25". Back, where the screen inside has no answer: "" leaves the blueprint.
function handlers.zoom(n, text)
    local win = windowOf(n)
    local ws = win and win.workspace
    if not (ws and win.blueprint and ws.maximized == win) then return end
    local z = tonumber(text)
    if not z then ws:toggleBlueprint(win) return end
    win.blueprint.place.z = z
    ws:blueprintZoomed(win)
    ws:dirty("ui", win.rect:copy())
end

function handlers.hide(n) require("apps/kos/windows").putAway(windowOf(n)) end

local function point(text)
    local x, y, scale = text:match("^(%-?%d+),(%-?%d+),([%d%.eE%-]+)$")
    return tonumber(x), tonumber(y), tonumber(scale)
end

function handlers.corner(_, text)
    local x, y = point(text)
    if not x then return end
    local stack = require("ui/uimanager")._window_stack
    local top = stack[#stack] and stack[#stack].widget
    require("apps/kos/almcorner").handle({ ges = "hold", pos = require("ui/geometry"):new{ x = x, y = y, w = 0, h = 0 } }, top)
end

for _, phase in ipairs{ "start", "move", "end" } do
    handlers["three-" .. phase] = function(_, text)
        local x, y, scale = point(text)
        if not x then return end
        local Windows = require("apps/kos/windows")
        Windows.threeFinger(phase, x, y, scale)
        if phase == "end" then Windows.fingersUp() end
    end
end

--- Called when the launcher woke KOReader.
function NativeWindow.wake()
    if not call then return end
    local events = NativeWindow.parseEvents(call("nativeTake"))
    if #events == 0 then return end
    require("ui/uimanager"):nextTick(function()
        for i, e in ipairs(events) do
            local n, follow = open[e.id], events[i + 1]
            -- of many moves in a row only the last one counts
            local old = e.name == "three-move" and follow and follow.name == "three-move" and follow.id == e.id
            if e.id == "program" then
                local ok, err = pcall(openProgram, e.text)
                if not ok then require("logger").err("NativeWindow: program", err) end
            elseif e.id == "widget" then
                local ok, err = pcall(require("apps/kos/wallwidget").event, e.name, e.text)
                if not ok then require("logger").err("WallWidget:", err) end
            elseif e.id == "recents" then
                local ok, err = pcall(require("apps/kos/closedwindows").event, e.name, e.text)
                if not ok then require("logger").err("ClosedWindows:", err) end
            end
            if n and handlers[e.name] and not old then
                local ok, err = pcall(handlers[e.name], n, e.text)
                if not ok then require("logger").err("NativeWindow:", e.name, err) end
            end
        end
    end)
end

return NativeWindow
