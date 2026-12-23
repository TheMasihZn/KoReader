--[[--
The Windows 11 taskbar: Start, search, Task View (all windows and desktops) and the apps in the middle; Wi-Fi, battery and the clock on the right.
It takes the place of the navigation bar (navbar.lua hands over to it while the Windows look is on),
so every app window and the desktop have it.

An app on the bar: tap opens it, brings its window to the front, or minimizes it when it is already in front.
Several windows of one app: tap lists them. Hold: pin or unpin, new window, close.
A short line under an icon = the app has a window; a longer blue one = that window is in front.
The clock area opens Quick settings; the narrow end at the far right shows the desktop.
At the left end: the arrow back to the start page, and the four dots that move with your voice (tap: dictate).

One bar for the whole screen: where ui/dock.lua can keep rows free at the bottom (Android), the voice wave plugin
hosts the bar there, under every window, books included. Taskbar.hosted is then true and no window has its own bar.
Elsewhere every window draws the bar itself.

    Taskbar.enabled(); Taskbar.height(); Taskbar:new{ width = w }
    Taskbar.heightInWindow()        0 while the bar is hosted at the bottom of the screen
    Taskbar.voice = { shown = fn, paint = fn(bb, rect, background), tap = fn }     set by the voice wave plugin
    Taskbar.entries(pins, windows, apps), Taskbar.layout(…), Taskbar.plan(…)     pure, tested in tools/corridor/winlook_test.lua
]]

local Taskbar = {}

---------------------------------------------------------------- pure

--- What stands on the bar: pinned apps in order, then running apps that aren't pinned.
-- Returns { { id, app, windows = {…}, pinned }, … }. Windows of no known app get an entry each.
function Taskbar.entries(pinned_apps, windows, apps)
    local out, by, known = {}, {}, {}
    for _, a in ipairs(apps or {}) do known[a.id] = known[a.id] or a end
    for _, a in ipairs(pinned_apps) do
        local e = { id = a.id, app = a, windows = {}, pinned = true }
        by[a.id] = e
        out[#out + 1] = e
    end
    for _, w in ipairs(windows) do
        local id = w.kos_app and w.kos_app.id
        local e = id and by[id]
        if not e then
            e = { id = id, app = id and (known[id] or w.kos_app) or nil, windows = {}, pinned = false }
            if id then by[id] = e end
            out[#out + 1] = e
        end
        e.windows[#e.windows + 1] = w
    end
    return out
end

--- Positions for a bar `w` wide: `count` app buttons of width `cell` after `fixed` buttons (Start, search).
-- Centred on the bar when that leaves the tray and the left end free, otherwise pushed aside; apps that don't
-- fit are dropped. Returns { x = first button, shown = number of apps }.
function Taskbar.plan(w, cell, fixed, count, tray_w, left_w)
    left_w = left_w or 0
    local room = math.max(0, w - tray_w - left_w)
    local shown = math.max(0, math.min(count, math.floor(room / cell) - fixed))
    local group = (fixed + shown) * cell
    local x = math.floor((w - group) / 2)
    x = math.max(left_w, math.min(x, left_w + room - group))
    return { x = x, shown = shown }
end

--- What the bar shows when it is `w` wide. A narrow bar (a folded phone) gives up the least needed parts, one step at
-- a time, until Start and `count` apps fit (counted up to 5): the date, Wi-Fi and battery, Task View (still on
-- holding Start), search (still in Start), and last some width of the back arrow and the voice.
-- dp(n) = n units in pixels; has = { arrow, voice, battery, twelve } = what there is to show, twelve = 12-hour clock.
-- Returns { arrow, voice, clock = widths (0 = not shown), date, status, tasks, search = shown or not, left, tray = widths
-- of the two ends, fixed = buttons before the apps, cell = least width of a button }.
function Taskbar.layout(w, count, dp, has)
    local l
    for step = 0, 5 do
        local small = step == 5
        l = {
            arrow = has.arrow and dp(small and 36 or 44) or 0,
            voice = has.voice and dp(small and 48 or 60) or 0,
            clock = dp(step == 0 and 76 or has.twelve and 62 or 42),
            date = step == 0, status = step < 2, tasks = step < 3, search = step < 4,
            cell = dp(small and 36 or 38),
        }
        l.left = l.arrow + l.voice
        l.tray = dp(12) + l.clock + dp(8) + dp(8)
        if l.status then l.tray = l.tray + dp(20) + (has.battery and dp(20) + dp(6) or 0) end
        l.fixed = 1 + (l.search and 1 or 0) + (l.tasks and 1 or 0)
        if l.left + l.tray + (l.fixed + math.min(count, 5)) * l.cell <= w then break end
    end
    return l
end

--- Keeps running apps when space is short: drops pinned apps that have no window first, from the end.
function Taskbar.fit(entries, n)
    local out = {}
    for i, e in ipairs(entries) do out[i] = e end
    for i = #out, 1, -1 do
        if #out <= n then break end
        if #out[i].windows == 0 then table.remove(out, i) end
    end
    while #out > n do table.remove(out) end
    return out
end

---------------------------------------------------------------- on the device

local Style = require("apps/kos/winstyle")

function Taskbar.enabled() return Style.enabled() end
--- On Android the bar fills the rows that Android's own taskbar covers when it slides up: nothing else is hidden then.
function Taskbar.height()
    local covered = require("apps/kos/androidbars").coveredRows()
    return math.max(Style.dp(48), math.min(covered, Style.dp(96)))
end
function Taskbar.heightInWindow() return Taskbar.hosted and 0 or Taskbar.height() end

local net = { at = 0 }
local function wifiOn() -- asking Android on every repaint would be slow
    if os.time() - net.at >= 10 then
        local ok, on = pcall(function() return require("ui/network/manager"):isWifiOn() end)
        net.on, net.at = ok and on, os.time()
    end
    return net.on
end

local function battery()
    local Device = require("device")
    if not Device:hasBattery() then return nil end
    local ok, level = pcall(function() return Device:getPowerDevice():getCapacity() end)
    return ok and tonumber(level) or nil
end

--- Is this window the one in front?
local function isFront(win)
    local Windows = require("apps/kos/windows")
    if Windows.isActive then return Windows.isActive(win) end
    if win._minimized then return false end
    local stack = require("ui/uimanager")._window_stack or {}
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w == win then return true end
        if w == win.workspace then return w.focused == win end
        if w.covers_fullscreen then return false end
    end
    return false
end

--- Files has no app window: it is KOReader's file browser at the bottom of the stack.
local function filesState()
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    local fm = FileManager and FileManager.instance
    if not fm then return false, false end
    local stack = require("ui/uimanager")._window_stack or {}
    for i = #stack, 1, -1 do
        if stack[i].widget == fm then return true, true end
        if stack[i].widget.covers_fullscreen then break end
    end
    return true, false
end

local function closeStart() require("apps/kos/winstart").close() end

local function tapEntry(e)
    closeStart()
    local Windows = require("apps/kos/windows")
    if e.id == "files" and select(2, filesState()) then return Windows.minimizeAll() end
    if #e.windows == 0 then return Style.open(e.app) end
    if #e.windows == 1 then
        local w = e.windows[1]
        if isFront(w) then Windows.minimize(w) else Windows.raise(w) end
        return
    end
    local UIManager = require("ui/uimanager")
    local dialog
    local rows = {}
    for _, w in ipairs(e.windows) do
        rows[#rows + 1] = {{ text = Windows.displayTitle(w), align = "left", callback = function()
            UIManager:close(dialog)
            Windows.raise(w)
        end }}
    end
    dialog = require("ui/widget/buttondialog"):new{ title = e.app and e.app.title, buttons = rows }
    UIManager:show(dialog)
end

local function holdEntry(e)
    closeStart()
    if #e.windows > 0 then return require("apps/kos/windows").windowMenu(e.windows[#e.windows]) end
    Style.appMenu(e.app)
end

-- One timer for all bars: at each full minute the bar on screen is redrawn, so the clock stays right.
local current, ticking
local function tick()
    local UIManager = require("ui/uimanager")
    local stack = UIManager._window_stack or {}
    if current and current.host then current.host:refresh() end
    for i = Taskbar.hosted and 0 or #stack, 1, -1 do -- the bar painted last belongs to the topmost full-screen window
        local w = stack[i].widget
        if w.covers_fullscreen then
            if current and current.dimen then UIManager:setDirty(w, "ui", current.dimen) end
            break
        end
    end
    UIManager:scheduleIn(60 - tonumber(os.date("%S")), tick)
end

local Bar
local function barClass()
    if Bar then return Bar end
    Bar = Style.panel():extend{}
    function Bar:draw(p)
        current = self
        if not ticking then
            ticking = true
            require("ui/uimanager"):scheduleIn(60 - tonumber(os.date("%S")), tick)
        end
        local dp, c = Style.dp, p.c
        local w, h = self.width, self.height
        p:rect(0, 0, w, h, c.bar)
        p:rect(0, 0, w, math.max(1, dp(1)), c.bar_line)

        local Windows = require("apps/kos/windows")
        local StartPage = require("apps/kos/startpage")
        local apps = Style.apps()
        local all = Taskbar.entries(Style.pick(apps, Style.pins("kos_win_taskbar")), Windows.list, apps)
        local twelve = G_reader_settings:isTrue("twelve_hour_clock")
        local level = battery()
        local voice = Taskbar.voice
        voice = voice and voice.shown() and voice or nil
        local l = Taskbar.layout(w, #all, dp, { arrow = StartPage.arrowEnabled(), voice = voice ~= nil, battery = level ~= nil, twelve = twelve })

        -- tray, from the right
        local datetime = require("datetime")
        local ends, ic = dp(12), dp(20)
        local x = w - ends
        p:rect(x + math.floor(ends / 3), math.floor(h * 0.3), math.max(1, dp(1)), math.floor(h * 0.4), c.pill)
        x = x - l.clock
        local line = math.floor(h * 0.36)
        p:text(datetime.secondsToHour(os.time(), twelve), x, math.floor(h * (l.date and 0.14 or 0.32)), l.clock, c.text, { size = 13, align = "right", middle = line })
        if l.date then p:text(os.date("%d/%m/%Y"), x, math.floor(h * 0.50), l.clock, c.text, { size = 13, align = "right", middle = line }) end
        x = x - dp(8)
        if l.status then
            if level then
                x = x - ic
                p:icon("battery" .. math.max(0, math.min(10, math.floor(level / 10 + 0.5))), x, math.floor((h - ic) / 2), ic)
                x = x - dp(6)
            end
            x = x - ic
            p:icon(wifiOn() and "wifi" or "wifi_off", x, math.floor((h - ic) / 2), ic)
        end
        local tray_x = w - l.tray
        p:hit(tray_x, 0, w - ends - tray_x, h, function()
            closeStart()
            for _, a in ipairs(Style.apps()) do if a.id == "quicktoggles" then return Style.open(a) end end
        end)
        p:hit(w - ends, 0, ends, h, function() closeStart(); Windows.minimizeAll() end)

        -- left end: back to the start page, the voice
        if l.arrow > 0 then
            -- a round button in the accent colour; it gives way a little while it is pressed
            local size = math.min(dp(32), l.arrow - dp(6)) - (self.back_pressed and dp(4) or 0)
            p:icon(Style.dark() and "back.night" or "back.day", math.floor((l.arrow - size) / 2) + dp(1),
                math.floor((h - size) / 2), size, true)
            p:hit(0, 0, l.arrow, h, function() self:pressBack(StartPage.back) end, function() self:pressBack(StartPage.go) end)
        end
        self.voice_rect = nil
        if voice then
            local top = math.max(1, dp(1))
            self.voice_rect = { x = p.x + l.arrow, y = p.y + top, w = l.voice, h = h - top }
            self:paintVoice(p.bb)
            p:hit(l.arrow, 0, l.voice, h, function() closeStart(); voice.tap() end)
        end

        -- Start, search, Task View, apps
        local icon = dp(26)
        -- the buttons move closer together before an app is left out
        local cell = math.max(l.cell, math.min(dp(46), math.floor((tray_x - l.left) / (l.fixed + #all))))
        local plan = Taskbar.plan(w, cell, l.fixed, #all, l.tray, l.left)
        local iy = math.floor((h - icon) / 2)
        local function button(i, front)
            local bx = plan.x + (i - 1) * cell
            if front then p:round(bx + dp(2), dp(4), cell - dp(4), h - dp(8), dp(4), c.active) end
            return bx, bx + math.floor((cell - icon) / 2)
        end
        local Start = require("apps/kos/winstart")
        local bx, ix = button(1, Start.isOpen())
        p:icon("start", ix, iy, icon, true)
        p:hit(bx, 0, cell, h, function() Start.toggle() end, function() closeStart(); Windows.showSwitcher() end)
        local at = 1
        if l.search then
            at = at + 1
            bx, ix = button(at)
            p:icon("search", ix + dp(1), iy + dp(1), icon - dp(2))
            p:hit(bx, 0, cell, h, function()
                closeStart()
                require("ui/uimanager"):broadcastEvent(require("ui/event"):new("ShowOverview"))
            end)
        end
        if l.tasks then
            at = at + 1
            bx, ix = button(at)
            p:icon("tasks", ix + dp(1), iy + dp(1), icon - dp(2))
            p:hit(bx, 0, cell, h, function() closeStart(); Windows.showSwitcher() end)
        end
        for i, e in ipairs(Taskbar.fit(all, plan.shown)) do
            local front = false
            for _, win in ipairs(e.windows) do front = front or isFront(win) end
            local running = #e.windows > 0
            if e.id == "files" then running, front = filesState() end
            bx, ix = button(i + l.fixed, front)
            p:app(e.app, ix, iy - dp(1), icon)
            if running then
                local lw = front and dp(16) or dp(6)
                p:round(bx + math.floor((cell - lw) / 2), h - dp(7), lw, dp(3), dp(1), front and c.accent or c.pill)
            end
            p:hit(bx, 0, cell, h, function() tapEntry(e) end, function() holdEntry(e) end)
        end
    end
    --- Shows the back button pressed, then acts: one step back, or on a long press straight to the desktop.
    function Bar:pressBack(act)
        local UIManager = require("ui/uimanager")
        self.back_pressed = true
        if self.host then self.host:refresh() else UIManager:setDirty("all", "ui") end
        UIManager:forceRePaint()
        self.back_pressed = nil
        if self.host then self.host:refresh() else UIManager:setDirty("all", "ui") end
        if require("apps/kos/winstart").isOpen() then closeStart() else act() end
    end

    --- The voice alone, where it was drawn last (while someone speaks this runs many times a second).
    function Bar:paintVoice(bb)
        local r, bg = self.voice_rect, Style.palette(Style.dark()).bar
        bb:paintRectRGB32(r.x, r.y, r.w, r.h, Style.color(bg))
        Taskbar.voice.paint(bb, r, bg)
    end
    return Bar
end

--- opts: width; host = the widget to refresh when the bar changes by itself (it needs a method refresh).
-- (The other options of NavBar are accepted and not needed.)
function Taskbar:new(opts)
    return barClass():new{ width = opts.width, height = Taskbar.height(), host = opts.host }
end

return Taskbar
