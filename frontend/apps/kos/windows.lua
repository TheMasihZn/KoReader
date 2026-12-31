-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Every open app window, full screen or in the split view: a list, a switcher,
and several windows (instances) of the same app.

* Each window remembers which app opened it; a second window of the same app
  is titled "Gemma 2", a third "Gemma 3", …
* Windows.showSwitcher(): all open windows. Tap = bring to front.
  Hold = bring to front / put in the split view / new window of that app / close.
* Windows.newInstance(win): another window of the same app (beside it in split view).
* Windows.place(win, place): floats a window or docks it left, right or bottom, or puts it in the
  centre beside the others, keeping its state (the app keeps talking to the same window object).
* Windows.toSplit(win): the same, into the centre.
* Windows.gatherAll(): all windows side by side in one screen. Windows.spreadAll(): each one floating on its own.
* Desktops: Windows.desktops() → { count, current }, switchDesktop(n), newDesktop(), closeDesktop(n), moveToDesktop(win, n).
* Windows.workArea(): the space left by stripes and open docks; the event WorkAreaChanged(Geom) follows a change.
* Setting kos_open_as = "window": apps open floating instead of full screen, unless they have a place of their own.

AppWindow and Workspace call add/remove themselves; apps do nothing.
]]

local Quantum = require("apps/kos/ui/quantum")
local ButtonDialog = require("ui/widget/buttondialog")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local Windows = {
    list = {},
    --- set by AppRegistry:launch() while an app is starting
    launching_app = nil,
}

function Windows.add(win, app)
    if win.in_switcher == false then return end -- e.g. the Home screen itself
    app = app or Windows.launching_app
    if app then
        win.kos_app = app
        local highest = 0
        for _, w in ipairs(Windows.list) do
            if w.kos_app and w.kos_app.id == app.id then
                highest = math.max(highest, w.kos_instance or 1)
            end
        end
        win.kos_instance = highest + 1
    end
    local Workspace = package.loaded["apps/kos/workspace"]
    win.desk = win.desk or Workspace and Workspace.current or 1
    local Corridor = package.loaded["apps/kos/corridor"]
    win.corridor = Corridor and Corridor.current() -- the UniOS in a window that it is in, or nil
    table.insert(Windows.list, win)
end

function Windows.remove(win)
    for i = #Windows.list, 1, -1 do
        if Windows.list[i] == win then table.remove(Windows.list, i) end
    end
end

--- The title to draw: "Gemma" for the first window, "Gemma 2" for the next…
function Windows.displayTitle(win)
    local title = win.title or ""
    if win.kos_instance and win.kos_instance > 1 and not (win.kos_app and win.kos_app.id == "texteditor") then -- a file's own name tells enough
        title = title .. " " .. win.kos_instance
    end
    return title
end

local PLACES = {
    float = _("floating"), left = _("docked left"), right = _("docked right"), bottom = _("docked at the bottom"),
}

local function GuestWindow() return require("apps/kos/guestwindow") end

local function isPane(win)
    return win.workspace ~= nil
end

local function raiseWidget(widget)
    local stack = UIManager._window_stack
    if type(stack) == "table" then
        for i, entry in ipairs(stack) do
            if entry.widget == widget then
                table.remove(stack, i)
                local at = #stack + 1
                while not widget.toast and at > 1 and stack[at - 1].widget.toast do at = at - 1 end -- under what always lies on top, as UIManager:show: the taskbar is painted and touched there
                table.insert(stack, at, entry)
                UIManager:setDirty(widget, "full")
                return true
            end
        end
    end
    return false
end

Windows.toFront = raiseWidget

--- The open window that is `widget` or holds it in its content, when UIManager doesn't know the widget itself.
local function hostOf(widget)
    for _, entry in ipairs(UIManager._window_stack) do if entry.widget == widget then return end end
    local function holds(w, depth)
        if w == widget then return true end
        for _, child in ipairs(depth < 30 and w or {}) do
            if type(child) == "table" and holds(child, depth + 1) then return true end
        end
    end
    for _, w in ipairs(Windows.list) do
        if (isPane(w) and w.workspace:isVisible(w) or not isPane(w) and UIManager:isWidgetShown(w))
            and (widget.moved_to == w or holds(w, 0)) then return w end
    end
end

--- A list in a window closes itself on Back or a swipe, as KOReader's full-screen lists do. UIManager doesn't have it in
-- its stack: it only told the list to let go of its texts, and the window stayed, with nothing alive in it. Now the window closes.
function Windows.installClose()
    if UIManager._kos_host_close then return end
    UIManager._kos_host_close = true
    local close = UIManager.close
    UIManager.close = function(um, widget, ...)
        local host = widget and hostOf(widget)
        if not host then return close(um, widget, ...) end
        if not isPane(host) or widget == host or widget.moved_to == host then return host:close() end
        host.workspace.focused = host
        host.workspace:onClose() -- as Back without the list: out of the full screen, into its dock, or closed
    end
end

--- Closes the keyboard if it types into this window, so it doesn't stay behind when the window goes.
function Windows.closeKeyboardOf(win)
    local KbdPlace = package.loaded["apps/kos/kbdplace"]
    local keyboard = KbdPlace and KbdPlace.keyboard
    local parent = keyboard and keyboard.visible and keyboard.inputbox and keyboard.inputbox.parent
    local s = parent and parent.in_corridor -- it types into a field of a corridor: does that one, or one round it, lie in `win`?
    while s do
        if (s.window.moved_to or s.window) == win then return keyboard.inputbox:onCloseKeyboard() end
        s = s.parent
    end
    if parent then parent = parent.in_corridor and parent.real or parent end
    if parent and (parent == win or parent.moved_to == win) then keyboard.inputbox:onCloseKeyboard() end
end

------------------------------------------------------------------------
-- The window bar (apps/kos/wintitlebar.lua): where it lies, and what its buttons do
------------------------------------------------------------------------

--- Is the bar at the lower edge of the windows, in reach of the thumb? (setting kos_win_controls)
function Windows.barAtBottom()
    local WinTitleBar = require("apps/kos/wintitlebar")
    return WinTitleBar.atBottom and WinTitleBar.atBottom() and true or false
end

--- Changes when a window's bar has to be built again although the window kept its size.
function Windows.barKey(win)
    local ws = win.workspace
    local other = ws and ws:neighbour(win)
    return table.concat({ "", tostring(Windows.barAtBottom()), tostring(other ~= nil), tostring(win.opacity),
        tostring(win.blueprint) }, "|")
end

--- Adds the window options that suit where `win` is now. A button without a callback is left out.
function Windows.barOptions(win, opts)
    if win.in_switcher == false then return opts end -- Home stays where it is
    -- One button floats the window or docks it, and Close takes it away: it stays in Android's recents.
    opts.on_minimize, opts.on_maximize = nil, nil
    opts.on_close = function() Windows.putAway(win) end
    local ws = win.workspace
    local app = win.kos_app or not win.desk and Windows.launching_app or nil -- a window learns its app just after its first layout
    opts.on_full = function() Windows.fullView(win) end
    if win.blueprint and ws and ws.maximized == win then
        -- nothing but the program, its zoom, and the way back
        local Blueprint = require("apps/kos/blueprint")
        opts.full = true
        if not win.blueprint.fixed then
            opts.subtitle = Blueprint.percent(Blueprint.zoomOf(win.blueprint))
            opts.on_zoomout = function() Blueprint.tap(win, 1 / Blueprint.STEP) end
            opts.on_zoomin = function() Blueprint.tap(win, Blueprint.STEP) end
            opts.on_zoomfit = function() Blueprint.tap(win) end
        end
        return opts
    end
    if require("apps/kos/appdrawer").enabled() then opts.on_apps = function() require("apps/kos/appdrawer").show(win) end end
    if app and app.id and not app.no_pair then opts.on_pair = function() Windows.pair(win) end end
    if not ws then
        opts.on_float = function() Windows.place(win, "float") end
        opts.on_split = function()
            local pane = Windows.place(win, "tile")
            if not pane.workspace:isSplit(pane) then pane.workspace:toggleSplit(pane) end
        end
        return opts
    end
    opts.floating = win.place == "float" and ws.maximized ~= win
    opts.split = ws:isSplit(win)
    opts.on_float = function() ws:floatOrDock(win) end
    opts.on_split = function() ws:toggleSplit(win) end
    if opts.split then
        opts.on_swap = function() ws:swapNeighbour(win) end
        opts.on_rotate = function() ws:rotateSplit(win) end
    end
    if opts.floating then
        opts.opacity = win.opacity or 1
        opts.on_opacity = function() ws:cycleOpacity(win) end
    end
    return opts
end

------------------------------------------------------------------------
-- App pairs: two apps that open together, side by side. They are listed on Home like apps (apps/kos/appregistry.lua).
------------------------------------------------------------------------

function Windows.pairs()
    return G_reader_settings and G_reader_settings:readSetting("kos_app_pairs") or {}
end

local function savePairs(list)
    G_reader_settings:saveSetting("kos_app_pairs", list)
    G_reader_settings:flush()
end

local function pairOf(a, b)
    for i, p in ipairs(Windows.pairs()) do
        if p.a == a and p.b == b or p.a == b and p.b == a then return p, i end
    end
end

function Windows.savePair(a, b, dir, share)
    local list = Windows.pairs()
    if pairOf(a.id, b.id) then return end
    table.insert(list, { a = a.id, b = b.id, title = a.title .. " + " .. b.title, dir = dir or "row", share = share or 0.5 })
    savePairs(list)
    UIManager:show(InfoMessage:new{ text = T(_("%1 is on Home now and opens both."), list[#list].title), timeout = 3 })
end

local function askRemovePair(p, i)
    UIManager:show(require("ui/widget/confirmbox"):new{
        text = T(_("Remove the pair %1 from Home? The apps stay."), p.title),
        ok_text = _("Remove"),
        ok_callback = function()
            local list = Windows.pairs()
            table.remove(list, i)
            savePairs(list)
        end,
    })
end

--- The pair button. Beside another window: keeps the two as a pair (or offers to remove it).
-- Otherwise: a list of the other open windows and of the saved pairs.
function Windows.pair(win)
    local app = win.kos_app
    local ws = win.workspace
    local other, split, i, j
    if ws then other, split, i, j = ws:neighbour(win) end
    if other and other.kos_app and not other.kos_app.no_pair and other.kos_app.id ~= app.id then
        local p, at = pairOf(app.id, other.kos_app.id)
        if p then askRemovePair(p, at) return end
        local first, second, k = win, other, i
        if j < i then first, second, k = other, win, j end
        Windows.savePair(first.kos_app, second.kos_app, split.dir, split.sizes[k] / (split.sizes[i] + split.sizes[j]))
        return
    end
    local dialog
    local rows, seen = {}, { [app.id] = true }
    local function row(text, fn, hold)
        rows[#rows + 1] = {{ text = text, callback = function() UIManager:close(dialog) fn() end,
            hold_callback = hold and function() UIManager:close(dialog) hold() end or nil }}
    end
    for _, w in ipairs(Windows.list) do
        local o = w.kos_app
        if o and o.id and not o.no_pair and not seen[o.id] and not pairOf(app.id, o.id) then
            seen[o.id] = true
            row(T(_("New pair with %1"), o.title), function()
                Windows.savePair(app, o)
                Windows.openPair(pairOf(app.id, o.id))
            end)
        end
    end
    for at, p in ipairs(Windows.pairs()) do
        row(T(_("Open %1"), p.title), function() Windows.openPair(p) end, function() askRemovePair(p, at) end)
    end
    if #rows == 0 then
        UIManager:show(InfoMessage:new{ text = _("Open a second app, then tap this again to keep both as a pair."), timeout = 4 })
        return
    end
    dialog = ButtonDialog:new{ title = _("App pairs"), buttons = rows }
    UIManager:show(dialog)
end

--- Opens both apps of a pair, or brings their windows back.
function Windows.openPair(p)
    local AppRegistry = require("apps/kos/appregistry")
    local desk = Windows.desktops().current
    local function windowOf(id)
        local function find()
            for i = #Windows.list, 1, -1 do
                local w = Windows.list[i]
                if w.kos_app and w.kos_app.id == id and w.desk == desk then return w end
            end
        end
        local win = find()
        if not win then
            for _, app in ipairs(AppRegistry:getApps()) do
                if app.id == id then AppRegistry:launch(app, { split = { place = "tile" } }) break end
            end
            win = find()
        end
        return win and (isPane(win) and win or Windows.place(win, "tile"))
    end
    local a = windowOf(p.a)
    local b = windowOf(p.b)
    if a and b then
        raiseWidget(a.workspace)
        a.workspace:showPair(a, b, p.dir, p.share)
    end
end

--- Takes a window off the screen but keeps it in the window list, then shows the app launcher.
-- Bring it back from the window switcher (Windows.raise).
function Windows.minimize(win)
    if isPane(win) then win.workspace:hidePane(win) return end
    if win._minimized then return end
    Windows.closeKeyboardOf(win)
    win._minimized = true
    win._keep_in_list = true
    UIManager:close(win)
    UIManager:nextTick(function()
        UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
    end)
end

--- Brings a window to the front (and focuses it, in the split view).
function Windows.raise(win)
    local Corridor = package.loaded["apps/kos/corridor"]
    if Corridor and Corridor.hop(win, Windows.raise) then return end
    local Workspace = package.loaded["apps/kos/workspace"]
    if Workspace and win.desk and win.desk ~= Workspace.current then Windows.switchDesktop(win.desk) end
    if win._minimized and not isPane(win) then
        win._minimized = nil
        -- Closing the window freed the pictures of its texts: build the content again, or painting it crashes.
        if win._layout then win:_layout() end
        UIManager:show(win)
        UIManager:setDirty(win, "full")
        return
    end
    if isPane(win) then
        raiseWidget(win.workspace)
        win.workspace:showPane(win)
    else
        raiseWidget(win)
    end
end

--- The Close button: off the screen, but not ended (apps/kos/closedwindows.lua).
function Windows.putAway(win) require("apps/kos/closedwindows").putAway(win) end

--- Shows a window again that was put away. `target`: where, as Windows.targetFor gives it; nil = the whole screen.
function Windows.restore(win, target)
    local Workspace = require("apps/kos/workspace")
    table.insert(Windows.list, win)
    win.desk = Workspace.current
    if isPane(win) then
        local opts = { pane = win }
        for k, v in pairs(target or { place = "tile", max = true, auto = true }) do opts[k] = v end
        Workspace:getInstance():addPane({}, opts)
    elseif target then
        Windows.place(win, target.place or "tile", target)
    else
        win._minimized = true
        Windows.raise(win)
    end
end

--- Another window of the same app. In the split view it opens beside `win`.
function Windows.newInstance(win)
    local app = win.kos_app
    if app and app.single then
        UIManager:show(InfoMessage:new{ text = app.id == "book" and _("Only one book can be open at a time.") or T(_("%1 can be open only once."), app.title), timeout = 3 })
        return
    end
    if not app then
        UIManager:show(InfoMessage:new{ text = _("This window wasn't opened from the Home screen, so I don't know its app."), timeout = 3 })
        return
    end
    local AppRegistry = require("apps/kos/appregistry")
    if isPane(win) then
        AppRegistry:launch(app, { split = { next_to = win }, new = true })
    else
        AppRegistry:launch(app, { new = true })
    end
end

--- `new` takes the place of `old` in the window list (a window that moves between full screen and the workspace).
function Windows.replace(old, new)
    new.kos_app, new.kos_instance, new.desk = old.kos_app, old.kos_instance, old.desk
    for i, w in ipairs(Windows.list) do
        if w == old then Windows.list[i] = new return end
    end
    table.insert(Windows.list, new)
end

--- Moves any window, without restarting its app: "tile" (centre, beside the others), "float",
-- or docked "left", "right", "bottom" (apps/kos/workspace.lua). Returns the window's pane.
-- @param opts optional { want = {x,y,w,h} } where a floating window goes, in pixels
function Windows.place(win, place, opts)
    win = win.moved_to or win
    local Workspace = require("apps/kos/workspace")
    local ws = Workspace:getInstance()
    if isPane(win) then
        win.workspace:placePane(win, place, opts)
        return win
    end
    local params = {
        title = win.title, subtitle = win.subtitle, build = win.build,
        on_close = win.on_close, confirm_close = win.confirm_close,
        max_content_dp = win.max_content_dp,
    }
    win.on_close = nil
    if not win._minimized then
        win._keep_in_list = true -- its entry in the list goes to the pane
        UIManager:close(win)
    end
    local shares = opts and opts.shares
    if opts and opts.want then shares = require("apps/kos/docklayout").toShares(ws:area(), opts.want) end
    local pane = ws:addPane(params, { place = place, window = win, shares = shares,
        room = opts and opts.room, max = opts and opts.max, opacity = opts and opts.opacity })
    -- The app still holds the old window: send its calls to the pane.
    for _, method in ipairs{ "refresh", "setTitle", "close", "goHome" } do
        win[method] = function(_, ...) return pane[method](pane, ...) end
    end
    win.moved_to = pane
    if not ws.batch and not (opts and opts.auto) then Windows.rememberPlace(pane, place) end
    return pane
end

--- The button "full": the program on the whole screen, where its content can be zoomed and moved like a blueprint
-- (apps/kos/blueprint.lua); again: back to where it was. Any window, or the open book on the whole screen.
function Windows.fullView(win)
    win = win.moved_to or win
    if win == GuestWindow().book() then
        win = GuestWindow().placeBook("tile", { auto = true })
        win.was_full = true
    elseif not isPane(win) then
        if win.in_switcher == false then return end
        local ws = require("apps/kos/workspace"):getInstance()
        ws.batch = true -- not a choice of a place
        local ok, pane = pcall(Windows.place, win, "tile")
        ws.batch = nil
        if not ok then logger.err("Windows: no full screen:", pane) return end
        win = pane
        win.was_full = true
    end
    win.workspace:toggleBlueprint(win)
    return win
end

--- The same for the window in front.
function Windows.fullViewInFront()
    for _, w in ipairs(Windows.list) do
        if Windows.isActive(w) and w.in_switcher ~= false then return Windows.fullView(w) end
    end
    local book = GuestWindow().book()
    if book then return Windows.fullView(book) end
end

--- Moves a full-screen window into the split view, without restarting the app.
function Windows.toSplit(win)
    if isPane(win) then return win end
    return Windows.place(win, "tile")
end

--- A program's window opens again where and as large as its last one was. "full": it filled the screen.
function Windows.rememberPlace(win, place, shares)
    local app = win.kos_app
    if not (app and app.id and G_reader_settings) then return end
    require("apps/kos/windowstate").set(app.id, { place = place, shares = shares, opacity = place == "float" and win.opacity or nil,
        fit = place == "float" and win.fit and true or nil })
end

--- Maximized is remembered too, for apps that have a place to come back to.
function Windows.rememberMax(win, max)
    local app = win.kos_app
    if not (app and app.id and G_reader_settings) then return end
    local WindowState = require("apps/kos/windowstate")
    local saved = WindowState.get(app.id)
    if not saved then
        if not win.fit then return end
        saved = { place = "float", fit = true }
    end
    WindowState.set(app.id, { place = saved.place, shares = saved.shares, opacity = saved.opacity, fit = saved.fit, max = max or nil })
end

--- Programs open in small windows that make room for each other (setting kos_make_room, default on).
function Windows.makesRoom()
    return G_reader_settings ~= nil and G_reader_settings:nilOrTrue("kos_make_room")
end

--- The smallest window a program works in: its own window.minWidth and window.minHeight in dp, else a small phone's.
function Windows.smallest(app)
    local Screen = require("device").screen
    local w = app and app.window or {}
    return Quantum.scale(w.minWidth or 320), Quantum.scale(w.minHeight or 480)
end

--- Where a new window goes: nil = full screen, or addPane options for the workspace.
-- The program's last place and size first; a program that was never open gets its smallest window.
-- With kos_make_room off: a window opened while the workspace is in front joins it (setting kos_open_in_layout,
-- default on), others fill the screen.
function Windows.targetFor(app)
    if not G_reader_settings then return nil end
    local saved = app and app.id and require("apps/kos/windowstate").get(app.id)
    local room = Windows.makesRoom() and app ~= nil
    if saved and saved.place and saved.place ~= "full" then
        return { place = saved.place, shares = saved.shares, max = saved.max, opacity = saved.opacity, fit = saved.fit, auto = true, room = room }
    end
    if saved and saved.place == "full" and room then
        return Windows.othersVisible() and { place = "tile", auto = true, room = true } or nil
    end
    if room then return { place = "float", auto = true, room = true, smallest = true } end
    if app and G_reader_settings:readSetting("kos_open_as") == "window" then return { place = "float", auto = true } end
    if not G_reader_settings:nilOrTrue("kos_open_in_layout") then return nil end
    local Workspace = package.loaded["apps/kos/workspace"]
    local ws = Workspace and Workspace.instance
    if ws and ws:isInFront() and ws:hasSideWindows() then return { place = app and "tile" or "float", auto = true } end
end

-- The full-screen window or book the user sees now; a new window would hide it.
local function fullInFront()
    for _, w in ipairs(Windows.list) do
        if not isPane(w) and (Windows.isActive(w) or Windows.isBehindWorkspace(w)) then return w end
    end
    local book = GuestWindow().book()
    if book and (Windows.isActive(book) or Windows.isBehindWorkspace(book)) then return book end
end

--- Is a program or a book on the screen now?
function Windows.othersVisible()
    if fullInFront() then return true end
    local Workspace = package.loaded["apps/kos/workspace"]
    local ws = Workspace and Workspace.instance
    return ws ~= nil and ws:isInFront() and ws:_hasContent()
end

--- A full-screen window becomes a piece of the layout before a new window opens over it.
function Windows.joinLayout()
    local w = fullInFront()
    if not w then return end
    local book = GuestWindow().book()
    local ws = require("apps/kos/workspace"):getInstance()
    ws.batch = true -- not a choice of the user for this app
    local ok, err = pcall(function()
        if w == book then GuestWindow().placeBook("tile", { auto = true })
        else Windows.place(w, "tile") end
    end)
    ws.batch = nil
    if not ok then logger.err("Windows: could not make room:", err) return end
    local pane = w == book and GuestWindow().bookPane() or w.moved_to
    if pane then pane.was_full = true end
    return pane
end

--- The space for full-screen windows: the screen above the bar, without the stripes and open docks beside them.
function Windows.workArea()
    local Workspace = require("apps/kos/workspace")
    local ws = Workspace.instance
    if ws and ws.shown then return ws:workArea() end
    local Screen = require("device").screen
    local NavBar = require("apps/kos/navbar")
    return require("ui/geometry"):new{ x = 0, y = 0, w = Screen:getWidth(),
        h = Screen:getHeight() - (NavBar.enabled() and NavBar.height() or 0) }
end

local announced
function Windows.announceWorkArea()
    local area = Windows.workArea()
    local key = table.concat({ area.x, area.y, area.w, area.h }, ",")
    if key == announced then return end
    announced = key
    UIManager:broadcastEvent(Event:new("WorkAreaChanged", area))
end

--- Is this full-screen window behind the workspace's docks?
function Windows.isBehindWorkspace(win)
    local Workspace = package.loaded["apps/kos/workspace"]
    local ws = Workspace and Workspace.instance
    if not (ws and ws.shown) or ws.covers_fullscreen then return false end
    for _, entry in ipairs(UIManager._window_stack) do
        if entry.widget == ws then return false end
        if entry.widget == win then return true end
    end
    return false
end

------------------------------------------------------------------------
-- All windows at once
------------------------------------------------------------------------

local function allInto(fn)
    local ws = require("apps/kos/workspace"):getInstance()
    ws:inBatch(function()
        local full = {}
        for _, w in ipairs(Windows.list) do
            if not isPane(w) and w.desk == ws.desk then table.insert(full, w) end
        end
        for _, w in ipairs(full) do Windows.place(w, "tile") end
        if ws.desk == 1 and GuestWindow().book() then GuestWindow().placeBook("tile", { auto = true }) end
        fn(ws)
    end)
end

function Windows.gatherAll() allInto(function(ws) ws:gather() end) end
function Windows.spreadAll() allInto(function(ws) ws:spread() end) end

------------------------------------------------------------------------
-- Desktops
------------------------------------------------------------------------

function Windows.desktops()
    local Workspace = require("apps/kos/workspace")
    return { count = Workspace.desktop_count, current = Workspace.current }
end

--- Shows desktop n: its windows as they were left; the others keep theirs.
function Windows.switchDesktop(n)
    local Workspace = require("apps/kos/workspace")
    if n == Workspace.current or n < 1 or n > Workspace.desktop_count then return end
    local old = Workspace.instance
    for _, w in ipairs(Windows.list) do
        if not isPane(w) and w.desk == Workspace.current then
            w._shown_on_desk = not w._minimized or nil
            if not w._minimized then
                Windows.closeKeyboardOf(w)
                w._minimized, w._keep_in_list = true, true
                UIManager:close(w)
            end
        end
    end
    if old then
        old._shown_on_desk = old.shown
        for _, p in ipairs(old:allPanes()) do Windows.closeKeyboardOf(p) end
        old:hideWorkspace()
    end
    Workspace.current = n
    Workspace.instance = Workspace.desktops[n]
    local any = false
    for _, w in ipairs(Windows.list) do
        if not isPane(w) and w.desk == n and w._shown_on_desk then
            w._shown_on_desk = nil
            Windows.raise(w)
            any = true
        end
    end
    local ws = Workspace.instance
    if ws and ws._shown_on_desk then
        ws._shown_on_desk = nil
        ws:show()
        any = true
    end
    if not any then UIManager:broadcastEvent(Event:new("ShowAppLauncher")) end
end

function Windows.newDesktop()
    local Workspace = require("apps/kos/workspace")
    Workspace.desktop_count = Workspace.desktop_count + 1
    Windows.switchDesktop(Workspace.desktop_count)
end

--- Sends a window to desktop n, which stays in the background.
function Windows.moveToDesktop(win, n)
    local Workspace = require("apps/kos/workspace")
    win = win.moved_to or win
    if n > Workspace.desktop_count then Workspace.desktop_count = n end
    if win.desk == n then return end
    local other = isPane(win) and Workspace.onDesktop(n)
    if other then
        win.workspace:handOver(win, other)
        other._shown_on_desk = true
    else
        win.desk = n
        if not win._minimized then
            Windows.closeKeyboardOf(win)
            win._minimized, win._keep_in_list, win._shown_on_desk = true, true, true
            UIManager:close(win)
        end
    end
end

--- Closes a desktop; its windows go to the one before it (from the first: to the second).
function Windows.closeDesktop(n)
    local Workspace = require("apps/kos/workspace")
    if Workspace.desktop_count < 2 then return end
    local into = n > 1 and n - 1 or 2
    if Workspace.current == n then Windows.switchDesktop(into) end
    for _, w in ipairs({ unpack(Windows.list) }) do
        if w.desk == n then Windows.moveToDesktop(w, into) end
    end
    local moved = {}
    for i, ws in pairs(Workspace.desktops) do
        ws.desk = i > n and i - 1 or i
        moved[ws.desk] = ws
    end
    Workspace.desktops = moved
    for _, w in ipairs(Windows.list) do if w.desk > n then w.desk = w.desk - 1 end end
    if Workspace.current > n then Workspace.current = Workspace.current - 1 end
    Workspace.desktop_count = Workspace.desktop_count - 1
end

--- Where to send `win`: one of the other desktops, or a new one.
function Windows.desktopMenu(win)
    local d, dialog = Windows.desktops(), nil
    local rows = {}
    for n = 1, d.count + 1 do
        if n ~= win.desk then
            rows[#rows + 1] = {{ text = n > d.count and _("New desktop") or T(_("Desktop %1"), n), callback = function()
                UIManager:close(dialog)
                Windows.moveToDesktop(win, n)
            end }}
        end
    end
    dialog = ButtonDialog:new{ title = _("Move to another desktop"), buttons = rows }
    UIManager:show(dialog)
end

------------------------------------------------------------------------
-- Three fingers (apps/kos/threefinger.lua)
------------------------------------------------------------------------

local pinched -- the full-screen window under the fingers

function Windows.threeFinger(phase, x, y, scale)
    local Workspace = package.loaded["apps/kos/workspace"]
    local ws = Workspace and Workspace.instance
    if ws and ws:isInFront() and ws:threeFinger(phase, x, y, scale) then return end
    if phase == "start" then
        pinched = nil
        for _, w in ipairs(Windows.list) do
            if not isPane(w) and (Windows.isActive(w) or Windows.isBehindWorkspace(w)) then pinched = w end
        end
        local book = not pinched and GuestWindow().book()
        if book and (Windows.isActive(book) or Windows.isBehindWorkspace(book)) then pinched = book end
    elseif phase == "end" and pinched then
        local win = pinched
        pinched = nil
        if scale > 0.92 then return end
        local Screen = require("device").screen
        ws = require("apps/kos/workspace"):getInstance()
        local want = require("apps/kos/docklayout").scale(ws:area(), scale, 0, 0, ws.min_size or Quantum.scale(140))
        if win == GuestWindow().book() then GuestWindow().placeBook("float", { want = want }) return end
        Windows.place(win, "float", { want = want })
    end
end

--- Can what lies at this point of the screen be dragged? (apps/kos/dragshape.lua)
function Windows.isGrip(x, y)
    local Workspace = package.loaded["apps/kos/workspace"]
    local ws = Workspace and Workspace.instance
    return ws and ws:isInFront() and ws:isGrip(require("ui/geometry"):new{ x = x, y = y, w = 0, h = 0 }) or false
end

--- All fingers left the screen: a drag that is still going lost its end.
function Windows.fingersUp()
    local Workspace = package.loaded["apps/kos/workspace"]
    local ws = Workspace and Workspace.instance
    if ws and ws:_dragging() then
        UIManager:nextTick(function() ws:_cancelDrag() end)
    end
end

--- Is this the window the user is working in? (for a taskbar)
function Windows.isActive(win)
    if win._minimized then return false end
    if isPane(win) then return win.workspace.focused == win and win.workspace:isInFront() end
    local stack = UIManager._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w == win then return true end
        if w.covers_fullscreen then return false end
    end
    return false
end

--- Puts every full-screen app window into the split view.
function Windows.allToSplit()
    local full = {}
    for _, w in ipairs(Windows.list) do
        if not isPane(w) then table.insert(full, w) end
    end
    for _, w in ipairs(full) do Windows.toSplit(w) end
    if #full == 0 then
        UIManager:show(InfoMessage:new{ text = _("No full-screen windows."), timeout = 2 })
    end
end

--- Window shape picker for an app (and `win` right now). Any aspect ratio.
function Windows.shapeMenu(app_id, win)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function apply(ratio)
        if app_id then
            if ratio then G_reader_settings:saveSetting("kos_ratio_" .. app_id, ratio)
            else G_reader_settings:delSetting("kos_ratio_" .. app_id) end
            G_reader_settings:flush()
        end
        for _i, w in ipairs(Windows.list) do
            if (win and w == win) or (app_id and w.kos_app and w.kos_app.id == app_id) then if w.setRatio then w:setRatio(ratio) end end
        end
    end
    local function opt(text, r)
        return { text = text, callback = function() UIManager:close(dialog) apply(r) end }
    end
    dialog = ButtonDialog:new{
        title = _("Window shape"),
        buttons = {
            { opt(_("Fill the screen"), nil) },
            { opt("1:1", 1), opt("4:3", 4 / 3), opt("3:2", 3 / 2) },
            { opt("3:4", 3 / 4), opt("2:3", 2 / 3), opt("9:16", 9 / 16) },
            { opt("16:9", 16 / 9), opt("21:9", 21 / 9), opt("32:9", 32 / 9) },
            { { text = _("Other…"), callback = function()
                UIManager:close(dialog)
                local MultiInputDialog = require("ui/widget/multiinputdialog")
                local d
                d = MultiInputDialog:new{
                    title = _("Window shape: width : height"),
                    fields = {
                        { description = _("Width"), text = "16", input_type = "number" },
                        { description = _("Height"), text = "10", input_type = "number" },
                    },
                    buttons = {{
                        { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
                        { text = _("Apply"), is_enter_default = true, callback = function()
                            local f = d:getFields()
                            UIManager:close(d)
                            local w, h = tonumber(f[1]), tonumber(f[2])
                            if w and h and h > 0 and w / h >= 0.1 and w / h <= 10 then apply(w / h) end
                        end },
                    }},
                }
                UIManager:show(d)
                d:onShowKeyboard()
            end } },
        },
    }
    UIManager:show(dialog)
end

local function windowMenu(win, after)
    local dialog
    local function act(fn) return function() UIManager:close(dialog); fn(); if after then after() end end end
    dialog = ButtonDialog:new{
        title = Windows.displayTitle(win),
        buttons = {
            {{ text = _("Bring to front"), callback = act(function() Windows.raise(win) end) }},
            {{ text = _("Close"), callback = act(function() win:close() end) }},
            { { text = _("Dock left"), callback = act(function() Windows.place(win, "left") end) },
              { text = _("Dock bottom"), callback = act(function() Windows.place(win, "bottom") end) },
              { text = _("Dock right"), callback = act(function() Windows.place(win, "right") end) } },
            { { text = _("Float"), callback = act(function() Windows.place(win, "float") end) },
              { text = _("Beside the others"), callback = act(function() Windows.place(win, "tile") end) } },
            {{ text = _("Full screen with zoom"), callback = act(function() Windows.raise(win) Windows.fullView(win) end) }},
            {{ text = _("Move to another desktop…"), callback = act(function() Windows.desktopMenu(win) end) }},
            {{ text = _("Another window in the 1/3 slot"), enabled = win.kos_app ~= nil,
               callback = act(function() require("apps/kos/assistslot").openApp(win.kos_app) end) }},
            {{ text = _("New window of this app"), enabled = win.kos_app ~= nil, callback = act(function() Windows.newInstance(win) end) }},
            {{ text = _("Window shape…"), callback = act(function() Windows.shapeMenu(win.kos_app and win.kos_app.id, win) end) }},
        },
    }
    UIManager:show(dialog)
end
Windows.windowMenu = windowMenu

--- All open windows: tap one to bring it to the front, hold it for more.
function Windows.showSwitcher()
    local Menu = require("ui/widget/menu")
    local Closed = require("apps/kos/closedwindows")
    local desk = Windows.desktops()
    local menu
    local function items()
        local t = {}
        for i = #Windows.list, 1, -1 do -- newest first
            local w = Windows.list[i]
            table.insert(t, {
                text = Windows.displayTitle(w),
                mandatory = (desk.count > 1 and T(_("Desktop %1"), w.desk or 1) .. " · " or "") .. (w._minimized and _("minimized") or (isPane(w) and (PLACES[w.place] or _("split view")) or _("full screen"))),
                win = w,
            })
        end
        for i = #Closed.list, 1, -1 do
            local e = Closed.list[i]
            table.insert(t, { text = e.title, mandatory = _("closed"), closed = e, run = function() Closed.bringEntry(e) end })
        end
        local book, title = GuestWindow().book()
        if book then
            table.insert(t, { text = title, mandatory = _("full screen") .. " · " .. _("hold: put in a window"), book = true,
                run = function() raiseWidget(book) end })
        end
        table.insert(t, {
            text = _("Gather all windows into one screen"),
            separator_before = true,
            run = Windows.gatherAll,
        })
        table.insert(t, { text = _("Spread all windows out"), run = Windows.spreadAll })
        table.insert(t, {
            text = _("Minimize all"),
            run = Windows.minimizeAll,
        })
        for n = 1, desk.count do
            table.insert(t, {
                text = T(_("Desktop %1"), n), mandatory = n == desk.current and "✓" or nil, desk = n,
                run = function() Windows.switchDesktop(n) end,
            })
        end
        table.insert(t, { text = _("New desktop"), run = Windows.newDesktop })
        local windowed = G_reader_settings:readSetting("kos_open_as") == "window"
        table.insert(t, { text = _("Apps open"), mandatory = windowed and _("in a window") or _("full screen"), run = function()
            G_reader_settings:saveSetting("kos_open_as", windowed and "full" or "window")
            Windows.showSwitcher()
        end })
        return t
    end
    menu = Menu:new{
        title = T(_("Open windows (%1)"), #Windows.list),
        item_table = items(),
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
        onMenuSelect = function(_, item)
            UIManager:close(menu)
            if item.run then
                item.run()
            else
                Windows.raise(item.win)
            end
        end,
        onMenuHold = function(_, item)
            if item.closed then
                UIManager:show(require("ui/widget/confirmbox"):new{
                    text = T(_("End %1? What isn't saved in it is lost."), item.closed.title),
                    ok_text = _("End"),
                    ok_callback = function() UIManager:close(menu) Closed.drop(item.closed) end,
                })
            end
            if item.book then GuestWindow().bookMenu(function() UIManager:close(menu) end) end
            if item.win then windowMenu(item.win, function() UIManager:close(menu) end) end
            if item.desk and desk.count > 1 then
                UIManager:show(require("ui/widget/confirmbox"):new{
                    text = T(_("Close desktop %1? Its windows move to the desktop next to it."), item.desk),
                    ok_text = _("Close"),
                    ok_callback = function() UIManager:close(menu) Windows.closeDesktop(item.desk) end,
                })
            end
            return true
        end,
        close_callback = function() UIManager:close(menu) end,
    }
    UIManager:show(menu)
end

--- Minimize every window at once; the workspace hides with its docked, floating and centre windows. Works while windows are being
-- resized: a window in the middle of a resize is minimized like the others. Returns how many were minimized.
function Windows.minimizeAll()
    local n = 0
    for i = #Windows.list, 1, -1 do
        local w = Windows.list[i]
        if w and not isPane(w) and not w._minimized then
            w._minimized = true
            w._keep_in_list = true
            UIManager:close(w)
            n = n + 1
        end
    end
    local Workspace = package.loaded["apps/kos/workspace"]
    local ws = Workspace and Workspace.instance
    if ws and ws.shown then
        n = n + #ws:allPanes()
        ws:hideWorkspace()
    end
    -- One Home for all of them, not one per window.
    UIManager:nextTick(function()
        UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
    end)
    return n
end

function Windows.count()
    return #Windows.list
end

logger.dbg("Windows: loaded")
return Windows
