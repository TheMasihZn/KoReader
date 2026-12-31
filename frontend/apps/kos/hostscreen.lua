-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Screens that are not there: each one is a window of its own on the system of whoever looks (functions/hostWindows.function).

As with X11 forwarding, the program runs here and its window appears there. Such a screen has everything the real one has
for as long as something runs in it: its own pixels and size, its own window stack in UIManager, its own list of windows.
So programs, dialogs and menus need to know nothing about it: they show themselves as always, and land in it.

    HostScreen.launch(app, size)     a program (from AppRegistry) in a screen of its own
    HostScreen.monitor()             the real screen, looked at from outside
    HostScreen.all()                 the open ones, by id
    HostScreen.closeAll()            their windows come back to this device; nothing is lost
    HostScreen.current               the one something runs in right now, or nil

    screen:run(fn, …)                fn sees this screen as the only one; so does all it schedules
    screen:resize(w, h)              the window over there got another size
    screen:pointer(kind, x, y)       "down" | "move" | "up" | "wheel" (then x, y, steps)
    screen:text(s), screen:key(name, modifiers)
    screen:close()                   as the window's ✕; a program with unsaved work may ask first
    screen:frame()                   what changed since the last frame: x, y, w, h, RGBA (Zstandard), or nil

apps/kos/hostserver.lua carries them over. Nothing here changes anything until install() was called.
]]

local ffi = require("ffi")
local BB = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")
local Screen = Device.screen


local HostScreen = { current = nil, HOLD = 0.5, SWIPE = 0.5, LEAST = 120, MOST = 8192 }
HostScreen.__index = HostScreen

local open, count = {}, 0 -- by id

------------------------------------------------------------------------ what is exchanged while something runs in a screen

local function places()
    return UIManager, Screen, require("apps/kos/windows"), require("apps/kos/workspace")
end

local STACK = { "_window_stack", "_dirty", "_refresh_stack", "_refresh_func_stack" }

local function swap(s)
    local ui, screen, Windows, Workspace = places()
    for _, name in ipairs(STACK) do ui[name], s.ui[name] = s.ui[name], ui[name] end
    screen.bb, s.bb = s.bb, screen.bb
    screen.full_bb, s.full_bb = s.full_bb, screen.full_bb
    screen.screen_size, s.screen_size = s.screen_size, screen.screen_size
    Windows.list, s.list = s.list, Windows.list
    for _, name in ipairs{ "instance", "desktops", "current", "desktop_count" } do Workspace[name], s.space[name] = s.space[name], Workspace[name] end
    for _, p in ipairs(s.parts or {}) do p[1][p[2]], p.value = p.value, p[1][p[2]] end -- a corridor has more of its own (apps/kos/corridor.lua)
end

local function finish(s, before, ok, ...)
    swap(s)
    HostScreen.current = before
    if before then swap(before) end
    if not ok then error((...), 0) end
    return ...
end

--- Runs fn as if `s` were the screen; s = nil: the real one.
local function run(s, fn, ...)
    local before = HostScreen.current
    if before == s then return fn(...) end
    if before then swap(before) end
    if not s then
        HostScreen.current = nil
        local function back(ok, ...)
            HostScreen.current = before
            swap(before)
            if not ok then error((...), 0) end
            return ...
        end
        return back(pcall(fn, ...))
    end
    swap(s)
    HostScreen.current = s
    return finish(s, before, xpcall(fn, function(err)
        return type(err) == "string" and not err:find("stack traceback", 1, true) and debug.traceback(err, 2) or err
    end, ...))
end

function HostScreen:run(fn, ...)
    if self.main then return run(nil, fn, ...) end
    return run(self, fn, ...)
end

function HostScreen.outside(fn, ...) return run(nil, fn, ...) end

------------------------------------------------------------------------ made and ended

local function add(s)
    count = count + 1
    s.id = count
    open[s.id] = s
    return s
end

local function limit(n) return math.max(HostScreen.LEAST, math.min(HostScreen.MOST, math.floor(tonumber(n) or 0))) end

local function buffer(s)
    local bb = BB.new(s.w, s.h, s.bb_type or BB.TYPE_BBRGB32)
    local night = HostScreen.outside(function() return Screen.bb:getInverse() end)
    bb:fill(night == 1 and BB.COLOR_BLACK or BB.COLOR_WHITE)
    bb:setInverse(night) -- programs prepare their colours for it, as on the real screen
    return bb
end

--- A screen that no viewer gets: apps/kos/corridor.lua shows it in a window here. bb_type: of the kind of the screen it is copied to.
function HostScreen.blank(w, h, bb_type)
    HostScreen.install()
    local s = setmetatable({ w = limit(w), h = limit(h), title = "UniOS", list = {}, space = { desktops = {}, current = 1, desktop_count = 1 }, ui = {}, bb_type = bb_type }, HostScreen)
    for _, name in ipairs(STACK) do s.ui[name] = {} end
    s.screen_size = Geom:new{ x = 0, y = 0, w = s.w, h = s.h }
    s.bb = buffer(s)
    return s
end

function HostScreen.new(w, h) return add(HostScreen.blank(w, h)) end

function HostScreen.monitor()
    HostScreen.install()
    for _, s in pairs(open) do if s.main then return s end end
    local s = add(setmetatable({ main = true, title = "UniOS", w = Screen:getWidth(), h = Screen:getHeight() }, HostScreen))
    s:damaged(0, 0, s.w, s.h)
    return s
end

function HostScreen.all() return open end

function HostScreen:_free()
    if self.copy then self.copy:free() end
    if self.last then self.last:free() end
    self.copy, self.last, self.damage = nil, nil, nil
end

function HostScreen:_end()
    open[self.id] = nil
    self:_free()
end

--- A program's window (apps/kos/appwindow.lua gives it here). The second window of a program gets a screen of its own.
function HostScreen.open(class, params)
    local s = HostScreen.current
    if s.root then s = HostScreen.new(s.asked_w or s.w, s.asked_h or s.h) end
    return s:run(function()
        local window = class:new(params)
        s.root = window
        local Windows = require("apps/kos/windows")
        Windows.add(window)
        s:setTitle(Windows.displayTitle(window))
        -- As large as its content: an almost empty window isn't as large as a full one (apps/kos/ui/fit.lua).
        local natural = window.content and require("apps/kos/windowcontent").natural(window, window.content, window.content_room)
        UIManager:show(window)
        if natural then
            s.asked_w, s.asked_h = s.w, s.h
            s:resize(s.w, natural)
        end
        return window
    end)
end

--- Which programs can't: screens of Android, which only it can draw, and the book, of which KOReader can have only one open.
local STAYS = { continue = true, intellij = true, qtodo = true, allapps = true, idetouchpad = true }
function HostScreen.can(app)
    if STAYS[app.id] or app.id == "windows" or app.id == "assistant" then return false end
    for _, p in ipairs(require("apps/kos/completeness").PROGRAMS) do
        if p[1] == app.id then return not (p[2] and p[2]:find("Android", 1, true)) end
    end
    return true
end

--- Returns its screen, or nil and why.
function HostScreen.launch(app, size)
    if not HostScreen.can(app) then return nil, "android" end
    local s = HostScreen.new(size.w, size.h)
    s.app, s.title = app.id, app.title
    local ok, why = s:run(function() return require("apps/kos/appregistry"):launch(app, { new = true }) end)
    return s, not ok and why or nil
end

function HostScreen:setTitle(title)
    if title and title ~= self.title then self.title, self.told = title, nil end
end

function HostScreen:resize(w, h)
    w, h = limit(w), limit(h)
    if self.main or w == self.w and h == self.h then return end
    self:run(function()
        self.w, self.h = w, h
        Screen.bb:free()
        Screen.bb = buffer(self)
        Screen.screen_size = Geom:new{ x = 0, y = 0, w = w, h = h }
        local size = Geom:new{ x = 0, y = 0, w = w, h = h }
        UIManager:broadcastEvent(Event:new("SetDimensions", size))
        UIManager:broadcastEvent(Event:new("ScreenResize", size))
        UIManager:setDirty("all", "ui")
    end)
    self:_free()
    self:damaged(0, 0, w, h)
end

local function top()
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if not w.toast then return w end
    end
end

function HostScreen:close()
    if self.main then return self:_end() end
    self:run(function()
        local widget, n = top(), #UIManager._window_stack
        if not widget then
            UIManager._window_stack = {}
        elseif widget == self.root then
            widget:close()
        else
            UIManager:sendEvent(Event:new("Close"))
            if #UIManager._window_stack == n and top() == widget then UIManager:close(widget) end
            -- the ✕ is for the window, not for the menu that is open in it
            if self.root and top() == self.root then self.root:close() end
        end
    end)
end

--- Nobody looks any more: what is open there opens on this device, as it is.
function HostScreen.closeAll()
    for _, s in pairs(open) do
        if not s.main then
            local windows, list = {}, {}
            s:run(function()
                for _, entry in ipairs(UIManager._window_stack) do windows[#windows + 1] = entry.widget end
                for _, w in ipairs(require("apps/kos/windows").list) do list[#list + 1] = w end
                UIManager._window_stack, require("apps/kos/windows").list = {}, {}
            end)
            HostScreen.outside(function()
                for _, w in ipairs(list) do table.insert(require("apps/kos/windows").list, w) end
                local size = Screen:getSize()
                for _, w in ipairs(windows) do
                    UIManager:show(w)
                    w:handleEvent(Event:new("SetDimensions", size))
                    w:handleEvent(Event:new("ScreenResize", size))
                end
                if windows[1] then UIManager:setDirty("all", "full") end
            end)
        end
        s:_end()
    end
end

------------------------------------------------------------------------ fingers, wheel and keys

local function gesture(name, ges)
    ges.ges, ges.time = name, time.now()
    UIManager:sendEvent(Event:new("Gesture", ges))
end

local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end

local function direction(dx, dy)
    local ax, ay = math.abs(dx), math.abs(dy)
    local ns, we = dy < 0 and "north" or "south", dx < 0 and "west" or "east"
    if ax > 0.5 * ay and ay > 0.5 * ax then return ns .. we end
    return ay > ax and ns or we
end

function HostScreen:_path(x, y)
    local d = self.down
    local dx, dy = x - d.x, y - d.y
    return { pos = at(x, y), start_pos = at(d.x, d.y), relative = { x = dx, y = dy }, distance = math.sqrt(dx * dx + dy * dy), direction = direction(dx, dy) }
end

function HostScreen:pointer(kind, x, y, steps)
    x, y = math.max(0, math.min(self.w - 1, math.floor(x))), math.max(0, math.min(self.h - 1, math.floor(y)))
    return self:run(function()
        local d = self.down
        if kind == "wheel" then
            local ges = { ges = "pan", distance = 200, relative = { x = 0, y = 100 * steps }, pos = at(x, y), time = time.now(),
                mousewheel_direction = steps, direction = steps > 0 and "south" or "north" }
            UIManager:sendEvent(Event:new("Pan", nil, ges))
            gesture("pan_release", { distance = 200, relative = ges.relative, pos = at(x, y), from_mousewheel = true })
        elseif kind == "down" then
            d = { x = x, y = y, since = time.now() }
            self.down = d
            gesture("touch", { pos = at(x, y) })
            d.hold = function()
                d.hold, d.held = nil, true
                gesture("hold", { pos = at(x, y) })
            end
            UIManager:scheduleIn(HostScreen.HOLD, d.hold)
        elseif d and kind == "move" then
            if not d.moved then
                if math.abs(x - d.x) + math.abs(y - d.y) < Screen:scaleByDPI(6) then return end
                d.moved = true
                if d.hold then UIManager:unschedule(d.hold) d.hold = nil end
            end
            gesture(d.held and "hold_pan" or "pan", self:_path(x, y))
        elseif d and kind == "up" then
            if d.hold then UIManager:unschedule(d.hold) end
            local ges = self:_path(x, y)
            self.down = nil
            if d.held then gesture("hold_release", ges)
            elseif not d.moved then gesture("tap", { pos = at(d.x, d.y) })
            elseif time.to_s(time.now() - d.since) < HostScreen.SWIPE then
                ges.pos, ges.end_pos = ges.start_pos, ges.pos
                gesture("swipe", ges)
            else gesture("pan_release", ges) end
        end
    end)
end

function HostScreen:text(s)
    if s ~= "" then self:run(function() UIManager:sendEvent(Event:new("TextInput", s)) end) end
end

local MODIFIERS = { "Alt", "Ctrl", "Shift" }
function HostScreen:key(name, held)
    local modifiers = {}
    for _, m in ipairs(MODIFIERS) do modifiers[m] = held and held[m] == true or false end
    self:run(function() UIManager:sendEvent(Event:new("KeyPress", require("device/key"):new(name, modifiers))) end)
end

------------------------------------------------------------------------ pictures

function HostScreen:damaged(x, y, w, h)
    local x2, y2 = math.min(self.w, math.ceil(x + w)), math.min(self.h, math.ceil(y + h))
    x, y = math.max(0, math.floor(x)), math.max(0, math.floor(y))
    if x2 <= x or y2 <= y then return end
    local d = self.damage
    if d then x, y, x2, y2 = math.min(x, d.x), math.min(y, d.y), math.max(x2, d.x2), math.max(y2, d.y2) end
    self.damage = { x = x, y = y, x2 = x2, y2 = y2 }
end

local room, raw = 0, nil -- one buffer for all, 32 bits a pixel
local function space(size)
    if room < size then room, raw = size, ffi.new("uint8_t[?]", size) end
    return raw
end

local function row(bb, x, y) return ffi.cast("uint8_t*", bb.data) + y * tonumber(bb.stride) + x * 4 end

function HostScreen:frame()
    local d = self.damage
    if not d then return end
    self.damage = nil
    if self.main and (self.w ~= Screen:getWidth() or self.h ~= Screen:getHeight()) then
        self.w, self.h, self.told = Screen:getWidth(), Screen:getHeight(), nil
        self:_free()
        d = { x = 0, y = 0, x2 = self.w, y2 = self.h }
    end
    local all = not self.last
    if all then
        self.copy, self.last = BB.new(self.w, self.h, BB.TYPE_BBRGB32), BB.new(self.w, self.h, BB.TYPE_BBRGB32)
        d = { x = 0, y = 0, x2 = self.w, y2 = self.h }
    end
    local bb = self.main and Screen.bb or self.bb
    local x, y, w, h = d.x, d.y, d.x2 - d.x, d.y2 - d.y
    local Sky = require("apps/kos/ui/sky") -- the colours come in on the way to a screen; this is that way
    if Sky.active() and bb:getType() == BB.TYPE_BBRGB32 and bb:getRotation() == 0 then
        Sky.into(self.copy, bb, x, y, w, h)
    else
        self.copy:blitFrom(bb, x, y, x, y, w, h)
        if bb:getInverse() == 1 and self.copy:canUseCbbTogether(bb) then self.copy:invertRect(x, y, w, h) end -- the C code copies without turning
    end
    if not all then -- a program often draws more anew than what changed
        local function same(line) return ffi.string(row(self.copy, x, line), w * 4) == ffi.string(row(self.last, x, line), w * 4) end
        while h > 0 and same(y) do y, h = y + 1, h - 1 end
        while h > 0 and same(y + h - 1) do h = h - 1 end
        if h == 0 then return end
    end
    local size = w * h * 4
    local p = space(size)
    for line = 0, h - 1 do
        local from = row(self.copy, x, y + line)
        ffi.copy(p + line * w * 4, from, w * 4)
        ffi.copy(row(self.last, x, y + line), from, w * 4)
    end
    local bytes, n = require("ffi/zstd").zstd_compress(p, size, 1)
    n = tonumber(n)
    local owner = BB.new(n, 1, BB.TYPE_BB8, bytes) -- the memory came from C; a buffer that owns it gives it back
    owner:setAllocated(1)
    local out = ffi.string(bytes, n)
    owner:free()
    return x, y, w, h, out
end

--- After every round of the main loop: paints what is dirty in the screens, and forgets the ones with nothing left in them.
function HostScreen.repaint()
    for _, s in pairs(open) do
        if not s.main then
            if s.bb:getInverse() ~= Screen.bb:getInverse() then -- night mode changed on the device
                s.bb:setInverse(Screen.bb:getInverse())
                s:run(function() UIManager:setDirty("all", "ui") end)
            end
            local ok, err = pcall(s.run, s, function() UIManager:_repaint() end)
            if not ok then logger.err("HostScreen: painting", s.title, "failed:", err) end
            if #s.ui._window_stack == 0 then s:_end() end
        end
    end
end

------------------------------------------------------------------------ where the rest of UniOS meets it

local IMPS = { "refreshFullImp", "refreshPartialImp", "refreshNoMergePartialImp", "refreshFlashPartialImp", "refreshUIImp",
    "refreshNoMergeUIImp", "refreshFlashUIImp", "refreshFastImp", "refreshA2Imp" }
-- The device's own business; a screen elsewhere has its own size and its own touches.
local OWN = { onSetDimensions = true, onScreenResize = true, onGesture = true, onKeyPress = true, onKeyRepeat = true, onTextInput = true,
    onWorkAreaChanged = true, onShowAppLauncher = true, onRedrawCurrentPage = true, onKeyboardPlacementChanged = true }

function HostScreen.install()
    if HostScreen.installed then return end
    HostScreen.installed = true

    local depth = 0
    for _, name in ipairs(IMPS) do
        local real = Screen[name]
        Screen[name] = function(screen, x, y, w, h, ...)
            local s = HostScreen.current
            if s then return s:damaged(x or 0, y or 0, w or s.w, h or s.h) end
            if depth == 0 then
                for _, m in pairs(open) do if m.main then m:damaged(x or 0, y or 0, w or m.w, h or m.h) end end
            end
            depth = depth + 1 -- one kind of refresh is often made of another
            local ok, err = pcall(real, screen, x, y, w, h, ...)
            depth = depth - 1
            if not ok then error(err, 0) end
        end
    end
    for _, name in ipairs{ "refreshWaitForLastImp", "beforePaint", "afterPaint" } do
        local real = Screen[name]
        Screen[name] = function(...) if not HostScreen.current then return real(...) end end
    end

    local repaint = UIManager._repaint
    UIManager._repaint = function(ui)
        repaint(ui)
        if not HostScreen.current and next(open) then
            HostScreen.repaint()
            if HostScreen.after_repaint then HostScreen.after_repaint() end
        end
    end

    -- What a program starts later still belongs to its window.
    local schedule = UIManager.schedule
    UIManager.schedule = function(ui, when, action, ...)
        local s = HostScreen.current
        if not s then return schedule(ui, when, action, ...) end
        local queue, before = ui._task_queue, {}
        for _, task in ipairs(queue) do before[task] = true end
        schedule(ui, when, action, ...)
        for _, task in ipairs(queue) do
            if not before[task] then task.action_in = s break end
        end
    end

    local broadcast = UIManager.broadcastEvent
    UIManager.broadcastEvent = function(ui, event)
        local handled = broadcast(ui, event)
        if not HostScreen.current and not OWN[event.handler] then
            for _, s in pairs(open) do if not s.main then s:run(broadcast, ui, event) end end
        end
        return handled
    end

    -- A program that is an event ("show the history") is answered by Files, which is only on the real screen.
    local send = UIManager.sendEvent
    UIManager.sendEvent = function(ui, event)
        local s = HostScreen.current
        if s and not s.root and not OWN[event.handler] and #ui._window_stack == 0 then
            local FileManager = package.loaded["apps/filemanager/filemanager"]
            if FileManager and FileManager.instance then return FileManager.instance:handleEvent(event) end
        end
        return send(ui, event)
    end

    -- The system over there has bars, buttons and a keyboard of its own. `there`: a corridor, which is a window here, keeps the real one.
    local function unless(module, name, value, there)
        local real = module[name]
        module[name] = function(...)
            local s = HostScreen.current
            if s and not (there and s.corridor) then return value end
            return real(...)
        end
    end
    unless(require("apps/kos/navbar"), "enabled", false, true)
    unless(require("apps/kos/ui/motion"), "enabled", false) -- it keeps pictures of one screen
    unless(require("apps/kos/windows"), "targetFor", nil, true)
    unless(require("apps/kos/restkeyboard"), "wanted", false)
    unless(require("apps/kos/fileswindow"), "wanted", true)
    unless(require("apps/kos/closedwindows"), "bring", false, true) -- what was put away waits on the device
    local VirtualKeyboard = require("ui/widget/virtualkeyboard")
    unless(VirtualKeyboard, "showKeyboard", nil, true)
    unless(VirtualKeyboard, "hideKeyboard", nil, true)
    local InputText = require("ui/widget/inputtext")
    local getKeyboardDimen = InputText.getKeyboardDimen
    InputText.getKeyboardDimen = function(...)
        if HostScreen.current then return Geom:new{ w = 0, h = 0 } end
        return getKeyboardDimen(...)
    end

    local input = Device.input
    if input and input.setClipboardText then
        local copy = input.setClipboardText
        input.setClipboardText = function(text, ...)
            if HostScreen.current and not HostScreen.current.corridor and HostScreen.copied then HostScreen.copied(text) end
            return copy(text, ...)
        end
    end
end

return HostScreen
