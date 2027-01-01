-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A UniOS inside a window of UniOS (functions/corridors.function).

masih, 2026-12-31: one corridor is the mother; each window in it can hold a corridor of its own, with the same settings: a
corridor of corridors. ("Corridor" is what UniOS was called first.)

Nothing is started a second time: it is one program with one data folder. A corridor is a screen that is not there
(apps/kos/hostscreen.lua) whose picture is painted in a window. It has its own Home, taskbar, windows, desktops, closed
programs, messages and ALM line. A corridor in a corridor works the same way, as deep as there is room.

    Corridor.open{ app = app, target = target }   a new one in a window; app: opens in it at once
    Corridor.sheet{ app =, w =, h =, slot =, title =, window =, view = }   one that `view`, a part of `window`, shows; it answers
                                view:holds(pos) -> the place in the corridor or nil, view:region(damage) -> what to refresh, view:front(),
                                view:bring(). barless = true: without a taskbar. bare = true: an empty screen without Home, for keys. The endless table (apps/kos/wall.lua) has many in one window
                                What a sheet understands, whether it shares the running program or is one of its own (corridorown.lua):
                                s:paint() (brings s.bb up to date; the changed part or nil), s:pending(), s:send(event), s:launch(id),
                                s:intent{ app = | package = | url = | search = | action =, extras = }, s:resize(w, h), s:sleep(yes),
                                s:unsaved() (asks the user first?), s:finish(); s.bb, s.w, s.h, s.title, s.ended
                                own = "<name>": a sandbox (corridorown.lua) that keeps its files and settings under that name; nil and why if it can't start
    Corridor.current()          the one something runs in right now, or nil: the mother
    Corridor.path(s)            its name for people, "Corridor › Corridor 2"; nil for the mother
    Corridor.at(pos)            the innermost one shown at this place of the mother's screen, or nil
    Corridor.inFront()          the innermost one whose window is in front, or nil
    Corridor.everywhere(fn)     runs fn in the mother and in each corridor
    Corridor.outside(fn, …)     runs fn in the mother
    Corridor.wraps(app)         does this program open in a corridor of its own? (setting kos_corridor_windows, off at first)

Settings are the user's own, the same everywhere. Only where windows lie is kept for each corridor (setting kos_corridors);
until a window is moved there it opens as in the mother.
In the mother only, whoever asks: the open book (KOReader can have one), what Android draws itself (IntelliJ, QTodo, All
apps, web pages) and the keyboard, which types into the corridor.
]]

local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HostScreen = require("apps/kos/hostscreen")
local SubScreen = require("apps/kos/subscreen")
local Seen = require("apps/kos/ui/seen")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen

local Corridor = {}

local open = {} -- the oldest first, so one inside another comes after it

---------------------------------------------------------------- pure

--- Is this setting about where windows lie? Those a corridor has for itself.
function Corridor.isOwn(key)
    return key == "kos_dock_sizes" or key == "kos_app_pairs" or key:match("^kos_place_") ~= nil or key:match("^kos_ratio_") ~= nil
end

--- A gesture as something at `rect` sees it. A finger that began inside may leave: its place then stays at the edge.
function Corridor.translate(ges, rect)
    local out = setmetatable({}, getmetatable(ges))
    for k, v in pairs(ges) do out[k] = v end
    for _i, key in ipairs{ "pos", "start_pos", "end_pos" } do
        local p = ges[key]
        if p then
            local q = setmetatable({}, getmetatable(p))
            for k, v in pairs(p) do q[k] = v end
            q.x = math.max(0, math.min(rect.w - 1, p.x - rect.x))
            q.y = math.max(0, math.min(rect.h - 1, p.y - rect.y))
            out[key] = q
        end
    end
    return out
end

---------------------------------------------------------------- which one

function Corridor.current()
    local s = HostScreen.current
    return s and s.corridor and s or nil
end

-- Only from the screen it is on (nil: the mother) into it: nothing that is being painted there may shape it.
local function run(s, fn, ...)
    if s then return SubScreen.outside(s.run, s, fn, ...) end
    return HostScreen.outside(SubScreen.outside, fn, ...)
end

function Corridor.outside(fn, ...) return run(nil, fn, ...) end

function Corridor.everywhere(fn)
    run(nil, fn)
    for _i, s in ipairs({ unpack(open) }) do run(s, fn) end
end

local function windowOf(s) return s.window and (s.window.moved_to or s.window) end

function Corridor.path(s)
    s = s or Corridor.current()
    if not s then return nil end
    local before = s.parent and s.parent.corridor and Corridor.path(s.parent)
    return (before and before .. " › " or "") .. (s.title_here or require("apps/kos/windows").displayTitle(windowOf(s)))
end

--- Is its window to be seen on the screen it is on? Call there.
local function shown(s)
    local win = windowOf(s)
    if not win or win._minimized then return false end
    local ws, stack = win.workspace, UIManager._window_stack
    if ws and not ws:isVisible(win) then return false end
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w == (ws or win) then return true end
        if w.covers_fullscreen then return false end
    end
    return false
end

--- Where corridors of both kinds are seen on the screen something runs in: rectangles.
function Corridor.places()
    local out, Own = {}, package.loaded["apps/kos/corridorown"]
    local function add(s) if s.window and s.view and s.view.region and shown(s) then out[#out + 1] = s.view:region() end end
    for _i, s in ipairs(open) do if not s.bare then add(s) end end
    for _name, s in pairs(Own and Own.open_ones or {}) do add(s) end
    return out
end

-- The windows of the screen something runs in: which corridor is the one in front, or lies at pos?
local function inside(pos)
    local stack = UIManager._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if not (w.toast or w.is_keyboard) then
            local win = w.allPanes and (pos and w:_paneAt(pos) or not pos and w.focused) or w
            for _i, s in ipairs(open) do
                if win == windowOf(s) and shown(s) then
                    local p = pos and s.view:holds(pos)
                    if p or not pos and s.view:front() then return s, p end
                end
            end
            return nil
        end
    end
end

local function innermost(pos)
    local s, p = inside(pos)
    if not s then return nil end
    return run(s, innermost, p) or s
end

function Corridor.at(pos) return innermost(pos) end
function Corridor.inFront() return run(nil, innermost) end

--- Brings its window to the front, and the windows it lies in.
local function bring(s)
    if s.parent and s.parent.corridor then bring(s.parent) end
    run(s.parent, function()
        require("apps/kos/windows").raise(windowOf(s))
        if s.view.bring then s.view:bring() end
    end)
end

--- A window of another corridor is wanted: goes there. True if it did.
function Corridor.hop(win, fn, ...)
    local s = win.corridor
    if s == Corridor.current() or s and s.ended then return false end
    if s then bring(s) end
    run(s, fn, win, ...)
    return true
end

---------------------------------------------------------------- its window

-- What is waiting to be painted, or was painted and not shown yet? A window that is covered stays dirty until it is seen again (its Home below a
-- program): that is no wait, else the mother paints round it at every turn of her loop, for ever, whoever woke her (masih, 2027-01-01 13:44).
local function pending(s)
    if s.damage or s.ui._refresh_stack[1] or s.ui._refresh_func_stack[1] then return true end
    if not next(s.ui._dirty) then return false end
    for key in pairs(s.ui._dirty) do if rawget(key, "own") or rawget(key, "workspace") then return true end end -- orders and panes of ui/own.lua, not in the stack
    for i = #s.ui._window_stack, 1, -1 do
        local w = s.ui._window_stack[i].widget
        if s.ui._dirty[w] then return true end
        if w.covers_fullscreen then return false end
    end
    return false
end

local View = Widget:extend{ screen = nil }

function View:getSize() return self.dimen end
function View:front() return self.at ~= nil end
function View:holds(pos) return self.at and self.at:contains(pos) and Geom:new{ x = pos.x - self.at.x, y = pos.y - self.at.y, w = 0, h = 0 } or nil end
function View:region(d) return self.at and (d and Geom:new{ x = self.at.x + d.x, y = self.at.y + d.y, w = d.x2 - d.x, h = d.y2 - d.y } or self.at) end

--- The lines of the grid in the part that was painted, on the page of the screen this runs in: the device's gets them in ui/sky.lua.
function Corridor.lines(d)
    local bb = Screen.bb
    if not require("apps/kos/ui/sky").active() or bb:getType() ~= require("ffi/blitbuffer").TYPE_BBRGB32 then return end
    local ok, err = pcall(require("apps/kos/ui/grid").draw, bb, nil, bb, { x = d.x, y = d.y, w = d.x2 - d.x, h = d.y2 - d.y })
    if not ok then logger.err("Corridor: no lines:", err) end
end

local Sheet = {} -- what every corridor understands

function Sheet:pending()
    if self.asleep or not pending(self) then return false end
    if not self.once or Seen.screen(self) then return true end -- its first picture is made in any case: it stands where the sheet will be seen
    self.looked = self.looked or function() end -- one more turn of the loop, which finds what is waiting
    Seen.waitFor(function() return Seen.screen(self) end, self.looked)
    return false
end

function Sheet:paint()
    local s = self
    local inverse = run(nil, function() return Screen.bb:getInverse() end)
    if s.bb:getInverse() ~= inverse then -- night mode was switched
        s.bb:setInverse(inverse)
        s.once = nil
        run(s, UIManager.setDirty, UIManager, "all", "ui")
    end
    if not s:pending() then return nil end
    s.painting = true
    local ok, err = pcall(run, s, UIManager._repaint, UIManager)
    s.painting = nil
    if not ok then logger.err("Corridor: painting failed:", err) end
    s.painted, s.damage, s.once = s.damage, nil, true
    if s.painted and not s.bare then run(s, Corridor.lines, s.painted) end
    return s.painted
end

--- Returns false when a drag began on empty room there (apps/kos/emptyroom.lua).
function Sheet:send(event) return run(self, require("apps/kos/emptyroom").send, event) end
function Sheet:resize(...)
    self.once = nil
    return HostScreen.resize(self, ...)
end
function Sheet:sleep(yes) self.asleep = yes or nil end

function Sheet:launch(id)
    run(self, function()
        local Registry = require("apps/kos/appregistry")
        local app = Registry.app(id)
        if app then Registry:launch(app, { new = true }) end
    end)
end

--- Only the mother talks to Android.
function Sheet:intent(o)
    if o.app then return self:launch(o.app) end
    return run(nil, Corridor.intent, o)
end

function View:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local s = self.screen
    if not s then return end
    s.view, self.at = self, Geom:new{ x = x, y = y, w = self.dimen.w, h = self.dimen.h }
    if s.w ~= self.dimen.w or s.h ~= self.dimen.h then s:resize(self.dimen.w, self.dimen.h) end
    s:paint()
    bb:blitFrom(s.bb, x, y, 0, 0, self.dimen.w, self.dimen.h)
end

local KEYS = { onKeyPress = true, onKeyRepeat = true, onTextInput = true }

function View:handleEvent(event)
    local s, name = self.screen, event.handler
    if not (s and self.at) then return false end
    if name == "onGesture" then
        local ges = event.args[1]
        local from = ges.ges:match("pan") and ges.start_pos or ges.pos
        if not (from and self.at:contains(from)) then return false end
        run(s, UIManager.sendEvent, UIManager, Event:new("Gesture", Corridor.translate(ges, self.at)))
        return true
    elseif KEYS[name] then
        -- Back at its Home is Back for the window it lies in
        local key = event.args[1]
        if name == "onKeyPress" and key.match and key:match({ Device.input.group.Back }) and run(s, function()
            return require("apps/kos/startpage").inFront()
        end) then return false end
        run(s, UIManager.sendEvent, UIManager, event)
        return true
    end
    return false -- the rest is not for its windows, or reaches them as it reaches the mother's
end

---------------------------------------------------------------- made and ended

local function parts()
    return {
        { require("apps/kos/wintaskbar"), "hosted" }, { require("apps/kos/wintaskbar"), "current" },
        { require("apps/kos/closedwindows"), "list", value = {} }, { require("apps/kos/statusline"), "now", value = {} },
        { require("apps/kos/almglance"), "current" }, { require("apps/kos/winstart"), "instance" },
        { require("apps/kos/focusring"), "window" }, { require("apps/kos/usearch"), "dialog" },
        { require("apps/kos/startpage"), "last" }, { require("apps/kos/wall"), "current" },
        { require("apps/kos/ui/grid"), "now", value = require("apps/kos/ui/grid").fresh() },
    }
end

--- Its Home, as the launcher plugin shows the mother's (event ShowAppLauncher).
local function home(args)
    if args and args.split then
        if require("apps/kos/appdrawer").enabled() then require("apps/kos/appdrawer").show(args.split.next_to, args.split) end
        return
    end
    for _i, e in ipairs(UIManager._window_stack) do
        if e.widget.name == "kos_desktop" then
            if args and args.only_if_closed then return end
            UIManager:close(e.widget)
            break
        end
    end
    require("apps/kos/windesktop").open()
end

local function slot(app)
    if app then return "app." .. app.id end
    local used, n = {}, 1
    for _i, s in ipairs(open) do used[s.slot] = true end
    while used["corridor." .. n] do n = n + 1 end
    return "corridor." .. n
end

-- Its windows hold what is not saved: they ask, each for itself.
local function asks(s)
    return run(s, function()
        local waiting = {}
        for _i, w in ipairs(require("apps/kos/windows").list) do if w.confirm_close then waiting[#waiting + 1] = w end end
        for _i, w in ipairs(waiting) do w:close() end
        for _i, w in ipairs(waiting) do
            for _j, still in ipairs(require("apps/kos/windows").list) do if w == still then return true end end
        end
        return false
    end)
end

local finish
function finish(s)
    if s.ended then return end
    for i = #open, 1, -1 do if open[i] and open[i].parent == s then finish(open[i]) end end -- also one whose window is gone already
    run(s, function()
        local Windows, Closed = require("apps/kos/windows"), require("apps/kos/closedwindows")
        local list = { unpack(Windows.list) }
        for _i, w in ipairs(list) do
            local ok, err = pcall(w.close, w, true)
            if not ok then logger.err("Corridor: a window did not close:", err) end
        end
        for i = #Closed.list, 1, -1 do Closed.drop(Closed.list[i]) end
        for i = #UIManager._window_stack, 1, -1 do
            local e = UIManager._window_stack[i]
            if e then UIManager:close(e.widget) end
        end
    end)
    s.ended = true
    for i, o in ipairs(open) do if o == s then table.remove(open, i) break end end
    s.bb:free()
end

function Corridor.open(o)
    o = o or {}
    Corridor.install()
    local AppWindow, Windows = require("apps/kos/appwindow"), require("apps/kos/windows")
    local parent, s, view = HostScreen.current, nil, nil
    local before = Windows.launching_app
    Windows.launching_app = o.app or before or require("apps/kos/appregistry").app("corridor")
    AppWindow.pending_target = o.target or AppWindow.pending_target
    local window
    window = AppWindow:open{
        title = o.app and o.app.title or _("Corridor"),
        build = function(_window, w, h)
            view = View:new{ screen = s, dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
            if s then s.view = view end
            return view
        end,
        confirm_close = function(_window, close) if not (s and asks(s)) then close() end end,
        on_close = function() if s then finish(s) end end,
    }
    Windows.launching_app = before
    if not view then return window end
    if not windowOf{ window = window }.edge then -- a UniOS reaches to the edges; a window in the layout doesn't take that from its options
        windowOf{ window = window }.edge = true
        windowOf{ window = window }:refresh()
    end
    s = Corridor.sheet{ app = o.app, w = view.dimen.w, h = view.dimen.h, slot = slot(o.app), window = window, view = view, parent = parent, made = function(new) s, view.screen = new, new end }
    return window, s
end

function Corridor.sheet(o)
    Corridor.install()
    if o.own then -- a sandbox: a second UniOS with memory, files and errors of its own
        local s, why = require("apps/kos/corridorown").new{ name = o.own, w = o.w, h = o.h, app = o.app, title = o.title, window = o.window, view = o.view, later = o.later, barless = o.barless }
        if s and o.made then o.made(s) end
        return s, why
    end
    local s = HostScreen.blank(o.w, o.h, Screen.bb:getType())
    for name, method in pairs(Sheet) do s[name] = method end
    s.corridor, s.parent, s.window, s.view, s.slot, s.title_here, s.parts = not o.bare, o.parent or HostScreen.current, o.window, o.view, o.slot, o.title, parts()
    open[#open + 1] = s
    if o.made then o.made(s) end
    if not o.bare then run(s, function()
        if o.barless then require("apps/kos/wintaskbar").hosted = "alone" end
        home()
        if o.app then require("apps/kos/appregistry"):launch(o.app, { new = true }) end
    end) end
    return s
end

Sheet.unsaved, Sheet.finish = asks, finish

--- An intent of Android, or a search in UniOS where there is no Android. False when nothing answers.
function Corridor.intent(o)
    if o.package then return require("apps/kos/androidapps").open(o.package) end
    if o.url then return Device:canOpenLink() and Device:openLink(o.url) and true or false end
    if o.search then
        if require("apps/kos/androidapps").start("android.intent.action.WEB_SEARCH", { query = o.search }) then return true end
        require("apps/kos/usearch").show(o.search)
        return true
    end
    return require("apps/kos/androidapps").start(o.action, o.extras)
end

--- Programs that have no window, or one that only the mother can have, open as always.
function Corridor.wraps(app)
    if HostScreen.current or not G_reader_settings:isTrue("kos_corridor_windows") then return false end
    return app.id ~= "corridor" and not (app.card or app.action or app.event or app.tap_only) and HostScreen.can(app)
end

---------------------------------------------------------------- typing

-- The keyboard is the mother's and types into a field of a corridor: what it does to the field happens there.
local function there(s, object)
    return setmetatable({}, {
        __index = function(t, key)
            if key == "real" then return object end
            if key == "in_corridor" then return s end
            if key == "in_window" then return true end -- ui/dock.lua gives it no strip of the mother's screen
            if key == "dialog_frame" then return nil end
            local v = object[key]
            if key == "parent" and type(v) == "table" then return there(s, v) end
            if type(v) ~= "function" then return v end
            return function(self, ...)
                if s.ended then return end
                return run(s, v, self == t and object or self, ...)
            end
        end,
        __newindex = function(_t, key, value) object[key] = value end,
    })
end

---------------------------------------------------------------- where the rest of UniOS meets it

-- About the screen or the front window itself: never for anyone else.
local LOCAL = { onSetDimensions = true, onScreenResize = true, onRedrawCurrentPage = true, onGesture = true, onKeyPress = true, onKeyRepeat = true,
    onTextInput = true, onClose = true, onCloseWidget = true, onShow = true, onWorkAreaChanged = true, onKeyboardPlacementChanged = true,
    onKosAppOpened = true }

--- The program of the mother that answers menus and actions: the file browser or the book.
local function main()
    for _i, m in ipairs{ "apps/reader/readerui", "apps/filemanager/filemanager" } do
        local ui = package.loaded[m]
        if ui and ui.instance then return ui.instance end
    end
end

-- An event of a program inside, that no window there took. Returns true when it was seen to.
local function answer(event)
    local name = event.handler
    if LOCAL[name] then return false end
    if name == "onShowAppLauncher" then home(event.args[1]) return true end
    if name == "onKosOpenApp" then
        local want = tostring(event.args[1]):lower()
        for _i, a in ipairs(require("apps/kos/appregistry"):getApps()) do
            if not a.tap_only and (a.id == event.args[1] or a.title:lower() == want) then
                UIManager:nextTick(function() require("apps/kos/appregistry"):launch(a) end)
                return true
            end
        end
        return true
    end
    -- A list or a menu of the file browser: it answers, and what it shows lands in the corridor.
    if name:match("^onShow") or name:match("^onAlm") or name:match("^onKosMinimize") or name:match("^onKosFullView") then
        local ui = main()
        if ui and ui:handleEvent(event) then return true end
    end
    return false
end

function Corridor.install()
    if Corridor.installed then return end
    Corridor.installed = true
    HostScreen.install()

    local repaint = UIManager._repaint
    UIManager._repaint = function(ui)
        local s = Corridor.current()
        if s then
            repaint(ui)
            -- something wants to be seen at once ("Loading…"), so the way up to the real screen is painted too
            if not s.painting then run(nil, UIManager._repaint, ui) end
            return
        end
        if not HostScreen.current then
            for i = #open, 1, -1 do -- the innermost first: it makes the one round it dirty
                local c = open[i]
                if c:pending() then
                    run(c.parent, function()
                        if not shown(c) then return end
                        UIManager:setDirty(windowOf(c), function()
                            local d = c.painted
                            c.painted = nil
                            return "ui", c.view:region(d)
                        end)
                    end)
                end
            end
        end
        repaint(ui)
    end

    local broadcast = UIManager.broadcastEvent
    UIManager.broadcastEvent = function(ui, event)
        local s = Corridor.current()
        if s then
            broadcast(ui, event)
            if not answer(event) and not LOCAL[event.handler] then run(nil, UIManager.broadcastEvent, ui, event) end -- a setting changed: for all
            return
        end
        broadcast(ui, event)
        if not HostScreen.current and not LOCAL[event.handler] and event.handler ~= "onShowAppLauncher" then
            for _i, c in ipairs({ unpack(open) }) do if not c.ended then run(c, broadcast, ui, event) end end
        end
    end

    local send = UIManager.sendEvent
    UIManager.sendEvent = function(ui, event)
        local s = Corridor.current()
        if not s or LOCAL[event.handler] then return send(ui, event) end
        for i = #ui._window_stack, 1, -1 do
            local w = ui._window_stack[i].widget
            if not w.toast then
                if w:handleEvent(event) then return end
                break
            end
        end
        if not answer(event) then run(nil, UIManager.sendEvent, ui, event) end
    end

    -- Where windows lie is each corridor's own.
    for _i, name in ipairs{ "readSetting", "saveSetting", "delSetting" } do
        local real = G_reader_settings[name]
        G_reader_settings[name] = function(settings, key, ...)
            local s = type(key) == "string" and Corridor.current()
            if not s or not Corridor.isOwn(key) then return real(settings, key, ...) end
            local all = settings.data.kos_corridors or {}
            local own = all[s.slot] or {}
            if name == "readSetting" then
                if own[key] ~= nil then return own[key] end
                return require("util").tableDeepCopy(real(settings, key, ...)) -- the mother's, not to be changed from here
            end
            all[s.slot], settings.data.kos_corridors = own, all
            own[key] = name == "saveSetting" and (...) or nil
            return settings
        end
    end

    -- Only the mother has these.
    local function only(module, name)
        local real = module[name]
        module[name] = function(...)
            if not Corridor.current() then return real(...) end
            return run(nil, real, ...)
        end
    end
    only(require("apps/reader/readerui"), "showReader")
    only(require("apps/kos/nativewindow"), "open")
    local VirtualKeyboard = require("ui/widget/virtualkeyboard")
    only(VirtualKeyboard, "setVisibility")
    only(VirtualKeyboard, "free")
    for _i, name in ipairs{ "init", "setInputBox" } do
        local real = VirtualKeyboard[name]
        VirtualKeyboard[name] = function(keyboard, field, ...)
            local s = Corridor.current()
            if not s then return real(keyboard, field, ...) end
            if name == "setInputBox" then field = there(s, field)
            elseif keyboard.inputbox and not keyboard.inputbox.in_corridor then keyboard.inputbox = there(s, keyboard.inputbox) end
            return run(nil, real, keyboard, field, ...)
        end
    end

    -- Its place is on the mother's screen: a corridor's window ends above it, so inside nothing has to.
    local function without(module, name, value)
        local real = module[name]
        module[name] = function(...)
            if Corridor.current() then return value end
            return real(...)
        end
    end
    without(require("apps/kos/kbdplace"), "get", { visible = false, mode = "docked" })
    without(require("apps/kos/workspace"), "keyboardSlot", nil)
    without(require("apps/kos/androidbars"), "coveredRows", 0)
end

return Corridor
