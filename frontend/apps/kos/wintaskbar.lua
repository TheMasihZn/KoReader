-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The taskbar, counted from the hand (setting kos_hand): Back, the controller, the controls, the voice, the apps; Wi-Fi, battery and
the clock at the far end. With the right hand Back lies at the lower right, with the left hand at the lower left.
The controller (masih, 2026-12-31 17:13, in the place of the Windows button): the program in front comes off the screen and lies on the
endless table with its controls (apps/kos/wall.lua, Wall.button); again: it has the whole screen. Hold it: its name, Home, the windows.
No place on the bar stays empty (masih, 17:25): after the pinned and running apps the others follow as far as there is room.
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

--- What the bar shows when it is `w` wide, in cells of `q` pixels (apps/kos/ui/grid.lua). A narrow bar (a folded phone) gives up
-- the least needed parts, one step at a time, until Home and `count` apps fit (counted up to 5): Wi-Fi and battery, then the date,
-- and last some width of the voice.
-- has = { arrow, voice, battery } = what there is to show.
-- Returns { arrow, voice, clock = widths (0 = not shown), date, status = shown or not, left, tray = widths
-- of the two ends, fixed = buttons before the apps (Home, the controls), cell = least width of a button }.
function Taskbar.layout(w, count, q, has)
    local l
    for step = 0, 2 do
        l = { arrow = has.arrow and q or 0, voice = has.voice and (step == 2 and q or 2 * q) or 0, clock = 2 * q, date = true, status = step == 0, cell = q }
        l.left = l.arrow + l.voice
        l.tray = l.clock + (l.status and (has.battery and 2 or 1) * q or 0)
        l.fixed = 2
        if l.left + l.tray + (l.fixed + math.min(count, 5)) * l.cell <= w then break end
    end
    return l
end

--- Other apps after them until the bar is full.
function Taskbar.fill(entries, apps, n)
    local out, there = {}, {}
    for i, e in ipairs(entries) do out[i] = e if e.id then there[e.id] = true end end
    for _i, a in ipairs(apps) do
        if #out >= n then break end
        if not there[a.id] then out[#out + 1] = { id = a.id, app = a, windows = {}, pinned = false } end
    end
    return out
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
    local screen = require("device").screen
    -- it lies on the lower edge, which stops the finger, and has what is left there over whole quanta: all above it is whole
    local over = (screen.full_bb or screen.bb):getHeight() % Style.q(1)
    return StatusLine.height() + math.max(Style.q(1), math.min(covered, Style.q(2))) + over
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

local function wall() return require("apps/kos/wall") end

--- Is this window the one in front?
local function isFront(win)
    local Windows = require("apps/kos/windows")
    if win.sheet then return wall().inFront() == win.wall and win.wall.full == win.sheet.id end -- on the endless table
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
        if w.sheet then
            if isFront(w) then w.wall:detach() else wall().bring(e.id) end
        elseif isFront(w) then Windows.minimize(w) else Windows.raise(w) end
        return
    end
    local UIManager = require("ui/uimanager")
    local dialog
    local rows = {}
    for _, w in ipairs(e.windows) do
        rows[#rows + 1] = {{ text = Windows.displayTitle(w), align = "left", callback = function()
            UIManager:close(dialog)
            if w.sheet then wall().bring(e.id) else Windows.raise(w) end
        end }}
    end
    dialog = require("ui/widget/buttondialog"):new{ title = e.app and e.app.title, buttons = rows }
    UIManager:show(dialog)
end

-- A long press opens a second row above the buttons (apps/kos/holdrow.lua): the name, then what is wanted most; as long again: the rest.
local function holdRow(title, ...) require("apps/kos/holdrow").open(title, { ... }, Taskbar.repaint) end

local function holdEntry(e)
    closeStart()
    local _ = require("gettext")
    local Windows = require("apps/kos/windows")
    local function pin(key, on, off)
        return { text = Style.isPinned(key, e.app.id) and off or on, callback = function()
            Style.togglePin(key, e.app.id)
            require("ui/uimanager"):setDirty("all", "ui")
        end }
    end
    local win = e.windows[#e.windows]
    if win and win.sheet then
        return holdRow(win.title, { { text = _("Close"), callback = function() win.wall:close(win.sheet) end }, { text = _("One more sheet"), callback = function()
            wall().open()
            win.wall:show(e.id, true)
        end }, pin("kos_win_taskbar", _("Pin"), _("Unpin")) }, { { text = _("Everything…"), callback = function() Style.appMenu(e.app) end } })
    elseif win then
        local first = { { text = _("Close"), callback = function() win:close() end } }
        if win.kos_app then first[2] = { text = _("New window"), callback = function() Windows.newInstance(win) end } end
        if e.app then first[#first + 1] = pin("kos_win_taskbar", _("Pin"), _("Unpin")) end
        return holdRow(Windows.displayTitle(win), first, {
            { text = _("Left"), callback = function() Windows.place(win, "left") end },
            { text = _("Below"), callback = function() Windows.place(win, "bottom") end },
            { text = _("Right"), callback = function() Windows.place(win, "right") end },
            { text = _("Float"), callback = function() Windows.place(win, "float") end },
            { text = _("Everything…"), callback = function() Windows.windowMenu(win) end } })
    end
    holdRow(e.app.title, { { text = _("Open"), callback = function() Style.open(e.app) end }, pin("kos_win_taskbar", _("Pin"), _("Unpin")), pin("kos_win_desktop", _("On Home"), _("Not on Home")) },
        { { text = _("Its page"), callback = function() require("apps/kos/docs").openFor(function() tapEntry(e) end) end }, { text = _("Everything…"), callback = function() Style.appMenu(e.app) end } })
end

-- One timer for all bars: at each full minute the bar on screen is redrawn, so the clock stays right.
local ticking -- Taskbar.current: the bar painted last; each corridor has its own (apps/kos/corridor.lua)
function Taskbar.onScreen()
    if Taskbar.hosted then return (require("ui/dock").reserved_bottom or 0) > 0 end
    return Taskbar.current ~= nil and G_reader_settings:nilOrTrue("kos_navbar")
end

--- Does this place lie on the bar that the window `w` shows?
function Taskbar.at(pos, w)
    local bar = Taskbar.current
    local function holds(o)
        if o == bar or o.bar == bar then return true end
        for _i, c in ipairs(o) do if type(c) == "table" and holds(c) then return true end end
        return false
    end
    return Taskbar.onScreen() and bar ~= nil and bar.dimen ~= nil and bar.dimen:contains(pos) and w ~= nil and holds(w)
end

--- The bar painted last belongs to the floating windows, or to the topmost full-screen window.
local function windowOf(current)
    local stack = require("ui/uimanager")._window_stack or {}
    for i = Taskbar.hosted and 0 or #stack, 1, -1 do
        local w = stack[i].widget
        if w.covers_fullscreen or current and rawget(w, "bar_widget") == current then return w end
    end
end

function Taskbar.repaint()
    local current = Taskbar.current
    if current and current.host then current.host:refresh() end
    local w = windowOf(current)
    if w and current and current.dimen then
        local x, y = current.dimen.x, current.dimen.y -- the bar alone, also when something lies over the page: nothing else has changed
        if not require("apps/kos/ui/own").paint(w, current.dimen, function(bb) current:paintTo(bb, x, y) end) then
            require("ui/uimanager"):setDirty(w, "ui", current.dimen)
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
    function Bar:burns_in() return Taskbar.current == self and windowOf(self) or nil end -- a message about work
    function Bar:draw(p)
        Taskbar.current = self
        if not ticking then
            ticking = true
            require("ui/uimanager"):scheduleIn(60 - tonumber(os.date("%S")), tick)
        end
        local dp, c = Style.dp, p.c
        local w, line_h = self.width, StatusLine.height()
        p:rect(0, 0, w, self.height, c.bar)
        local HoldRow = require("apps/kos/holdrow")
        if HoldRow.now then HoldRow.paint(p, w, line_h) else StatusLine.paint(p, w) end
        p = Style.painter(p.bb, p.x, p.y + line_h, self) -- the buttons below it
        local q, inset, low = Style.q(1), Style.inset(), self.height - line_h -- `low`: down to the edge of the screen a finger counts
        local h, out = q, w % q
        w = w - out

        local Windows = require("apps/kos/windows")
        local StartPage = require("apps/kos/startpage")
        local apps = Style.apps()
        local all = Taskbar.entries(Style.pick(apps, Style.pins("kos_win_taskbar")), wall().windows(Windows.list), apps)
        local twelve = G_reader_settings:isTrue("twelve_hour_clock")
        local level = battery()
        local voice = Taskbar.voice
        voice = voice and voice.shown() and voice or nil
        local l = Taskbar.layout(w, #all, q, { arrow = StartPage.arrowEnabled(), voice = voice ~= nil, battery = level ~= nil })

        -- Everything is counted from the hand (apps/kos/ui/focus.lua): Back lies at its end of the bar, then Home, the
        -- controls, the voice and the programs; the clock stands at the far end. at(x, width) = where that is on the bar.
        local Focus = require("apps/kos/ui/focus")
        local right = Focus.hand() ~= "left"
        local function at(x, width) return right and w - x - width or x end

        -- the far end
        local datetime = require("datetime")
        local ic = Style.size(24)
        local align = right and "left" or "right"
        -- with both hands Home lies at the other end, under the other thumb
        local both = Focus.hand() == "both"
        local far = both and l.cell or 0
        local x = w - far - l.clock
        local line = math.floor(h / 2)
        for i, text in ipairs{ datetime.secondsToHour(os.time(), twelve), os.date("%d/%m/%Y") } do
            p:text(text, at(x, l.clock) + inset, (i - 1) * line, l.clock - inset, c.text, { size = 12, align = align, middle = line })
        end
        if l.status then
            if level then
                x = x - q
                p:icon("battery" .. math.max(0, math.min(10, math.floor(level / 10 + 0.5))), at(x, q) + inset, inset, ic)
            end
            x = x - q
            p:icon(wifiOn() and "wifi" or "wifi_off", at(x, q) + inset, inset, ic)
        end
        local tray_x = w - l.tray - far
        p:hit(at(tray_x, l.tray), 0, l.tray, low, function()
            closeStart()
            Style.open(Style.appOf("quicktoggles"))
        end, function()
            local _ = require("gettext")
            holdRow(level and ("%s %d %%"):format(_("Battery"), level) or os.date("%H:%M"), { { text = _("Quick settings"), callback = function() Style.open(Style.appOf("quicktoggles")) end },
                { text = _("Task manager"), callback = function() Style.open(Style.appOf("tasks")) end }, { text = _("Desktop"), callback = function() Windows.minimizeAll() end } })
        end)
        local corner = dp(24) -- easy to hit: the finger is stopped by the corner of the screen
        if not both then p:hit(at(w - corner, corner), 0, corner, low, function() closeStart(); Windows.minimizeAll() end) end

        -- the hand's end: one step back
        if l.arrow > 0 then
            -- the arrow in the accent colour, no disc; it gives way a little while it is pressed
            local size = ic - (self.back_pressed and dp(4) or 0)
            p:icon("back", at(0, q) + math.floor((q - size) / 2), math.floor((h - size) / 2), size, c.accent)
            p:hit(at(0, l.arrow), 0, l.arrow + (right and out or 0), low, function() Focus.press("back") self:pressBack(StartPage.back) end, function()
                local _ = require("gettext")
                holdRow(_("Back"), { { text = _("Home"), callback = function() self:pressBack(StartPage.go) end } })
            end)
        end

        -- Home, the controls, the voice, the programs
        local icon, cell = ic, l.cell
        local first = both and 1 or 0
        local shown = Taskbar.plan(w, cell, l.fixed - first, #apps, l.tray + far, l.left).shown
        local iy = math.floor((h - icon) / 2)
        local function button(i, front)
            local bx = at(l.arrow + (i > l.fixed and l.voice or 0) + (i - 1 - first) * cell, cell)
            if both and i == 1 then bx = at(w - far, far) end
            local cell = both and i == 1 and far or cell
            if front then p:round(bx + dp(2), dp(4), cell - dp(4), h - dp(8), dp(4), c.active) end
            return bx, bx + math.floor((cell - icon) / 2)
        end
        local _ = require("gettext")
        local bx, ix = button(1, wall().inFront() ~= nil)
        p:app(Style.appOf("wall") or { id = "wall" }, ix, iy, icon)
        p:hit(bx, 0, cell, low, function() closeStart(); Focus.press("controller"); wall().button() end, function()
            closeStart()
            local there = wall().current
            there = there and not there.gone and there or nil
            holdRow(_("Endless table"), { { text = _("Home"), callback = StartPage.toggle }, { text = _("Windows"), callback = function() Windows.showSwitcher() end } },
                there and { { text = _("To work on"), callback = function()
                    wall().open()
                    if there.full then there:detach(true) end
                    there.over = false
                    there:_changed()
                end }, { text = _("Close the table"), callback = function()
                    if there.full then there:detach(true) end
                    local window = there.window.moved_to or there.window
                    window:close()
                end } } or {})
        end)
        bx, ix = button(2)
        p:icon("rings", ix, iy, icon)
        local ring_x = p.x + bx + math.floor(cell / 2)
        p:hit(bx, 0, cell, low, function() closeStart(); require("apps/kos/focusring").open(ring_x, require("device").screen:getHeight()) end,
            function()
                closeStart()
                local rows = { {}, {}, {} }
                for i, it in ipairs(require("apps/kos/focusring").items("over")) do
                    local row = rows[math.ceil(i / 5)]
                    if row then row[#row + 1] = { text = it.text, callback = function() it.tap(function() require("ui/uimanager"):setDirty("all", "ui") end) end } end
                end
                holdRow(_("Controls"), unpack(rows))
            end)

        self.voice_rect = nil
        if voice then
            local top = math.max(1, dp(1))
            local vx = at(l.arrow + (l.fixed - first) * cell, l.voice)
            self.voice_rect = { x = p.x + vx, y = p.y + top, w = l.voice, h = h - top }
            self:paintVoice(p.bb)
            p:hit(vx, 0, l.voice, low, function() closeStart(); voice.tap() end)
        end

        for i, e in ipairs(Taskbar.fill(Taskbar.fit(all, shown), apps, shown)) do
            local front = false
            for _, win in ipairs(e.windows) do front = front or isFront(win) end
            local running = #e.windows > 0
            if e.id == "files" then running, front = filesState() end
            bx, ix = button(i + l.fixed, front)
            p:app(e.app, ix, iy, icon)
            if running then
                local lw = front and dp(16) or dp(6)
                p:round(bx + math.floor((cell - lw) / 2), h - dp(4), lw, dp(3), dp(1), front and c.accent or c.pill)
            end
            p:hit(bx, 0, cell, low, function() tapEntry(e) end, function() holdEntry(e) end)
        end
    end
    --- Shows the back button pressed, then acts: one step back, or on a long press straight to the desktop.
    function Bar:pressBack(act)
        if require("apps/kos/informative").left then return end -- closing it was the step back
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
