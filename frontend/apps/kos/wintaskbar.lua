--[[--
The taskbar, counted from the hand (setting kos_hand): Back, Home, the controls, the voice, the apps; Wi-Fi, battery and
the clock at the far end. With the right hand Back lies at the lower right, with the left hand at the lower left.
The Home button opens the page with the open windows, all programs, the switches and search (windesktop.lua), so the
bar has no buttons for those; on that page it goes back to the window that was in front. Hold it for the window list.
It takes the place of the navigation bar (navbar.lua hands over to it while the Windows look is on),
so every app window and the desktop have it.

An app on the bar: tap opens it, brings its window to the front, or minimizes it when it is already in front.
Several windows of one app: tap lists them. Hold: pin or unpin, new window, close.
A short line under an icon = the app has a window; a longer blue one = that window is in front.
The clock area opens Quick settings; the narrow end beside it shows the desktop. The four dots move with your voice
(tap: dictate). The controls open around the finger (apps/kos/focusring.lua).

Above these buttons, one quantum high and part of the same bar: the fixed line for messages and ALM (apps/kos/statusline.lua).

One bar for the whole screen: where ui/dock.lua can keep rows free at the bottom (Android), the voice wave plugin
hosts the bar there, under every window, books included. Taskbar.hosted is then true and no window has its own bar.
Elsewhere every window draws the bar itself.

    Taskbar.enabled(); Taskbar.height(); Taskbar:new{ width = w }
    Taskbar.repaint()               draws the bar again; Taskbar.onScreen(): is there one?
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

--- Positions for a bar `w` wide: `count` app buttons of width `cell` after `fixed` buttons (Home).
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
-- a time, until Home and `count` apps fit (counted up to 5): the date, Wi-Fi and battery, and last some width of the
-- back arrow and the voice.
-- dp(n) = n units in pixels; has = { arrow, voice, battery, twelve } = what there is to show, twelve = 12-hour clock.
-- Returns { arrow, voice, clock = widths (0 = not shown), date, status = shown or not, left, tray = widths
-- of the two ends, fixed = buttons before the apps (Home, the controls), cell = least width of a button }.
function Taskbar.layout(w, count, dp, has)
    local l
    for step = 0, 3 do
        local small = step == 3
        l = {
            arrow = has.arrow and dp(small and 36 or 44) or 0,
            voice = has.voice and dp(small and 48 or 60) or 0,
            clock = dp(step == 0 and 76 or has.twelve and 62 or 42),
            date = step == 0, status = step < 2,
            cell = dp(small and 36 or 38),
        }
        l.left = l.arrow + l.voice
        l.tray = dp(12) + l.clock + dp(8) + dp(8)
        if l.status then l.tray = l.tray + dp(20) + (has.battery and dp(20) + dp(6) or 0) end
        l.fixed = 2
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
local StatusLine = require("apps/kos/statusline")

function Taskbar.enabled() return Style.enabled() end
--- On Android the bar fills the rows that Android's own taskbar covers when it slides up: nothing else is hidden then.
function Taskbar.height()
    local covered = require("apps/kos/androidbars").coveredRows()
    return StatusLine.height() + math.max(Style.q(1), math.min(covered, Style.q(2))) -- it lies on the lower edge, which stops the finger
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
local ticking -- Taskbar.current: the bar painted last; each corridor has its own (apps/kos/corridor.lua)
function Taskbar.onScreen()
    if Taskbar.hosted then return (require("ui/dock").reserved_bottom or 0) > 0 end
    return Taskbar.current ~= nil and G_reader_settings:nilOrTrue("kos_navbar")
end

function Taskbar.repaint()
    local UIManager, current = require("ui/uimanager"), Taskbar.current
    local stack = UIManager._window_stack or {}
    if current and current.host then current.host:refresh() end
    for i = Taskbar.hosted and 0 or #stack, 1, -1 do -- the bar painted last belongs to the topmost full-screen window
        local w = stack[i].widget
        if w.covers_fullscreen then
            if current and current.dimen then
                local over = 0 -- does something lie over the page?
                for n = i + 1, #stack do if not stack[n].widget.toast then over = over + 1 end end
                if over == 0 then -- the bar alone: nothing else has changed
                    current:paintTo(require("device").screen.bb, current.dimen.x, current.dimen.y)
                    UIManager:setDirty(nil, "ui", current.dimen)
                else
                    UIManager:setDirty(w, "ui", current.dimen)
                end
            end
            break
        end
    end
end

local function tick()
    local Corridor = package.loaded["apps/kos/corridor"]
    if Corridor then Corridor.everywhere(Taskbar.repaint) else Taskbar.repaint() end
    require("ui/uimanager"):scheduleIn(60 - tonumber(os.date("%S")), tick)
end

local Bar
local function barClass()
    if Bar then return Bar end
    Bar = Style.panel():extend{}
    function Bar:draw(p)
        Taskbar.current = self
        if not ticking then
            ticking = true
            require("ui/uimanager"):scheduleIn(60 - tonumber(os.date("%S")), tick)
        end
        local dp, c = Style.dp, p.c
        local w, line_h = self.width, StatusLine.height()
        p:rect(0, 0, w, self.height, c.bar)
        StatusLine.paint(p, w)
        p = Style.painter(p.bb, p.x, p.y + line_h, self) -- the buttons below it
        local h = self.height - line_h

        local Windows = require("apps/kos/windows")
        local StartPage = require("apps/kos/startpage")
        local apps = Style.apps()
        local all = Taskbar.entries(Style.pick(apps, Style.pins("kos_win_taskbar")), Windows.list, apps)
        local twelve = G_reader_settings:isTrue("twelve_hour_clock")
        local level = battery()
        local voice = Taskbar.voice
        voice = voice and voice.shown() and voice or nil
        local l = Taskbar.layout(w, #all, dp, { arrow = StartPage.arrowEnabled(), voice = voice ~= nil, battery = level ~= nil, twelve = twelve })

        -- Everything is counted from the hand (apps/kos/ui/focus.lua): Back lies at its end of the bar, then Home, the
        -- controls, the voice and the programs; the clock stands at the far end. at(x, width) = where that is on the bar.
        local Focus = require("apps/kos/ui/focus")
        local right = Focus.hand() ~= "left"
        local function at(x, width) return right and w - x - width or x end

        -- the far end
        local datetime = require("datetime")
        local ends, ic = dp(12), dp(20)
        local align = right and "left" or "right"
        -- with both hands Home lies at the other end, under the other thumb
        local both = Focus.hand() == "both"
        local far = both and l.cell or 0
        local x = w - far - ends
        p:rect(at(x + math.floor(ends / 3), math.max(1, dp(1))), math.floor(h * 0.3), math.max(1, dp(1)), math.floor(h * 0.4), c.pill)
        x = x - l.clock
        local line = math.floor(h * 0.36)
        p:text(datetime.secondsToHour(os.time(), twelve), at(x, l.clock), math.floor(h * (l.date and 0.14 or 0.32)), l.clock, c.text, { size = 13, align = align, middle = line })
        if l.date then p:text(os.date("%d/%m/%Y"), at(x, l.clock), math.floor(h * 0.50), l.clock, c.text, { size = 13, align = align, middle = line }) end
        x = x - dp(8)
        if l.status then
            if level then
                x = x - ic
                p:icon("battery" .. math.max(0, math.min(10, math.floor(level / 10 + 0.5))), at(x, ic), math.floor((h - ic) / 2), ic)
                x = x - dp(6)
            end
            x = x - ic
            p:icon(wifiOn() and "wifi" or "wifi_off", at(x, ic), math.floor((h - ic) / 2), ic)
        end
        local tray_x = w - l.tray - far
        p:hit(at(tray_x, l.tray - ends), 0, l.tray - ends, h, function()
            closeStart()
            for _, a in ipairs(Style.apps()) do if a.id == "quicktoggles" then return Style.open(a) end end
        end)
        local corner = math.max(ends, dp(24)) -- easy to hit: the finger is stopped by the corner of the screen
        if not both then p:hit(at(w - corner, corner), 0, corner, h, function() closeStart(); Windows.minimizeAll() end) end

        -- the hand's end: one step back
        if l.arrow > 0 then
            -- the arrow in the accent colour, no disc; it gives way a little while it is pressed
            local size = math.min(dp(32), l.arrow - dp(6)) - (self.back_pressed and dp(4) or 0)
            local bx, by, arrow = at(math.floor((l.arrow - size) / 2) + dp(1), size), math.floor((h - size) / 2), math.floor(size * 0.6)
            p:icon("back", bx + math.floor((size - arrow) / 2), by + math.floor((size - arrow) / 2), arrow, c.accent)
            p:hit(at(0, l.arrow), 0, l.arrow, h, function() Focus.press("back") self:pressBack(StartPage.back) end, function() self:pressBack(StartPage.go) end)
        end

        -- Home, the controls, the voice, the programs
        local icon = dp(26)
        -- the buttons move closer together before an app is left out
        local cell = math.max(l.cell, math.min(dp(46), Style.whole((tray_x - l.left) / (l.fixed + #all))))
        local first = both and 1 or 0
        local shown = Taskbar.plan(w, cell, l.fixed - first, #all, l.tray + far, l.left).shown
        local iy = math.floor((h - icon) / 2)
        local function button(i, front)
            local bx = at(l.arrow + (i > l.fixed and l.voice or 0) + (i - 1 - first) * cell, cell)
            if both and i == 1 then bx = at(w - far, far) end
            local cell = both and i == 1 and far or cell
            if front then p:round(bx + dp(2), dp(4), cell - dp(4), h - dp(8), dp(4), c.active) end
            return bx, bx + math.floor((cell - icon) / 2)
        end
        local bx, ix = button(1, StartPage.inFront())
        p:icon("home", ix, iy, icon)
        p:hit(bx, 0, cell, h, function() closeStart(); Focus.press("home"); StartPage.toggle() end, function() closeStart(); Windows.showSwitcher() end)
        bx, ix = button(2)
        p:icon("rings", ix, iy, icon)
        local ring_x = p.x + bx + math.floor(cell / 2)
        p:hit(bx, 0, cell, h, function() closeStart(); require("apps/kos/focusring").open(ring_x, require("device").screen:getHeight()) end)

        self.voice_rect = nil
        if voice then
            local top = math.max(1, dp(1))
            local vx = at(l.arrow + (l.fixed - first) * cell, l.voice)
            self.voice_rect = { x = p.x + vx, y = p.y + top, w = l.voice, h = h - top }
            self:paintVoice(p.bb)
            p:hit(vx, 0, l.voice, h, function() closeStart(); voice.tap() end)
        end

        for i, e in ipairs(Taskbar.fit(all, shown)) do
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
