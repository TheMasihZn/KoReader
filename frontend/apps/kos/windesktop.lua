-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Home of UniOS while the Windows look is on: one page that holds everything there is to do. From top to bottom:

    the open windows, as cards with their last picture   tap: go there; the cross: close; Arrange: side by side, desktops …
    the programs in their groups                         apps/kos/programgrid.lua, filled from the lower end up
    the controls in rings around the focus               apps/kos/focusring.lua; the programs flow round them
    search                                               a small button in the lower corner of the hand, one for each hand
    the keyboard                                         open until it is put away (apps/kos/restkeyboard.lua)

Nothing stays empty: without open windows their row isn't there and the programs get its room.
Hold a program for its menu, hold an empty spot for wallpaper and settings. A long press also fits the interface to
the size of the window. The launcher plugin opens this page (event ShowAppLauncher).

    Desktop.open(on_close) -> window with close() and refresh(), like an AppWindow
    Desktop.plan(w, h, windows, q, hand)      pure: the parts and their rectangles, tested in tools/corridor/winlook_test.lua
    Desktop.cards(w, count, least, most, gap)   pure: how many cards, and how wide
]]

local Desktop = {}

--- Pure: where the parts go on a page of w x h, cut into rows and columns of one quantum q from its lower edge up. Each part is
-- { x, y, w, h }; windows is nil without any. A low page (the keyboard is open) gives the windows a lower row, and none
-- where the programs with their name need all (below 6 rows); the taskbar has them too. Search is 2 quanta high and
-- a list: with both hands there is one at each side. The controls stand above it, the programs also beside it.
function Desktop.plan(w, h, windows, q, hand)
    local cols, rows = math.max(2, 2 * math.floor(w / (2 * q))), math.floor(h / q)
    local x, y, wide = 0, 0, cols * q -- on the lines of the grid, which begins in the upper left corner (ui/grid.lua)
    h = rows * q
    local out = { search = {} }
    local find, foot = math.min(4, hand == "both" and cols / 2 or cols) * q, 2 * q
    if hand ~= "left" then table.insert(out.search, { x = x + wide - find, y = h - foot, w = find, h = foot, side = "right" }) end
    if hand ~= "right" then table.insert(out.search, { x = x, y = h - foot, w = find, h = foot, side = "left" }) end
    if windows > 0 and rows >= 6 then
        out.windows = { x = x, y = y, w = wide, h = (rows < 16 and 2 or 4) * q }
        y = y + out.windows.h
    end
    out.programs = { x = x, y = y, w = wide, h = math.max(0, h - y) }
    out.controls = { x = x, y = math.min(y + q, math.max(0, h - foot)), w = wide, h = math.max(0, h - foot - y - q) } -- below the names of the groups
    return out
end

--- Pure: `count` cards in a row of width w, none narrower than `least` or wider than `most`.
-- Returns how many are shown, the width of one, and whether the last one stands for the rest.
function Desktop.cards(w, count, least, most, gap)
    local fit = math.max(1, math.floor((w + gap) / (least + gap)))
    local shown = math.min(count, fit)
    return shown, math.min(most, math.floor((w - (shown - 1) * gap) / math.max(1, shown))), count > fit
end

local Style = require("apps/kos/winstyle")
local Grid = require("apps/kos/programgrid")
local Focus = require("apps/kos/ui/focus")
local Ring = require("apps/kos/focusring")

local function desktopMenu(fx, fy)
    local UIManager = require("ui/uimanager")
    local Event = require("ui/event")
    local _ = require("gettext")
    local dialog
    local function row(text, fn)
        return {{ text = text, align = "left", callback = function() UIManager:close(dialog); fn() end }}
    end
    local rows = {
        row(_("Put the controls here"), function() Focus.setPoint(fx, fy) end),
        row(_("Change wallpaper"), function()
            local overview = require("pluginloader"):getPluginInstance("overview")
            if overview then overview:chooseWallpaper() end
        end),
    }
    if Focus.point() then
        table.insert(rows, 2, row(_("Put the controls into the corner"), function() Focus.setPoint() end))
    end
    if G_reader_settings:readSetting("overview_wallpaper") then
        rows[#rows + 1] = row(_("Default wallpaper"), function()
            G_reader_settings:delSetting("overview_wallpaper")
            UIManager:setDirty("all", "full")
        end)
    end
    local pictures = require("apps/kos/lastframe").enabled()
    rows[#rows + 1] = row(pictures and _("Show windows without pictures") or _("Show windows with their last picture"), function()
        G_reader_settings:saveSetting("kos_win_pictures", not pictures)
        UIManager:setDirty("all", "full")
    end)
    local Corridor = package.loaded["apps/kos/corridor"]
    if not (Corridor and Corridor.current()) then -- a choice for the mother
        local each = G_reader_settings:isTrue("kos_corridor_windows")
        rows[#rows + 1] = row(each and _("Open programs in plain windows") or _("Open each program in a corridor of its own"), function()
            G_reader_settings:saveSetting("kos_corridor_windows", not each)
        end)
    end
    rows[#rows + 1] = row(_("Open windows"), function() require("apps/kos/windows").showSwitcher() end)
    rows[#rows + 1] = row(_("Turn off the Windows look"), function()
        G_reader_settings:saveSetting("kos_win_look", false)
        UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
    end)
    dialog = require("ui/widget/buttondialog"):new{ title = _("Home"), buttons = rows }
    UIManager:show(dialog)
end

Desktop.menu = desktopMenu -- also on the endless table

local Window
local function windowClass()
    if Window then return Window end
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local Event = require("ui/event")
    local _ = require("gettext")
    Window = Style.panel():extend{ name = "kos_desktop", covers_fullscreen = true, paints_alone = true, takes_all = true, in_switcher = false,
        onPanelSwipe = function() end } -- replaced below: init looks whether there is one

    function Window:init()
        self.width, self.height = Screen:getWidth(), Screen:getHeight()
        self.programs = { page = 1 }
        Style.panel().init(self)
        -- the taskbar is a child, so its touches reach it first
        self:_bar()
    end

    function Window:_bar()
        self[1] = require("apps/kos/navbar").enabled() and require("apps/kos/wintaskbar"):new{ width = self.width } or nil
    end

    --- The open windows, the newest first.
    function Window:drawWindows(p, r)
        local Windows = require("apps/kos/windows")
        local LastFrame = require("apps/kos/lastframe")
        local dp, c = Style.dp, p.c
        local head, gap, inset = Style.q(1), 2 * Style.pad(), Style.inset()
        local count = #Windows.list
        p:text(_("Open windows"), r.x + Style.inset(), r.y, r.w - dp(100), c.text2, { size = 13, bold = true, middle = head })
        p:text(_("Arrange"), r.x, r.y, r.w - Style.inset(), c.accent, { size = 13, align = "right", middle = head })
        p:hit(r.x + r.w - dp(90), r.y, dp(90), head, Windows.showSwitcher)
        local shown, w, more = Desktop.cards(r.w + gap, count, Style.q(3), Style.q(5), 0)
        w = require("apps/kos/ui/grid").down(w) - gap -- each card begins on a line of the grid
        local y, h, title_h = r.y + head + Style.pad(), r.h - head - 2 * Style.pad(), Style.q(1) - 2 * Style.pad()
        for i = 1, shown do
            local x = r.x + (i - 1) * (w + gap)
            p:round(x, y, w, h, dp(8), c.card)
            if more and i == shown then
                p:text("+" .. count - shown + 1, x, y, w, c.text, { size = 20, align = "center", middle = h })
                p:hit(x, y, w, h, Windows.showSwitcher)
                break
            end
            local win = Windows.list[count + 1 - i]
            local app = win.kos_app
            p:hit(x, y, w, h, function() Windows.raise(win) end, function() Windows.windowMenu(win) end).opens = win
            local one = math.max(1, dp(1))
            if h - title_h < dp(40) then -- a low row: names only
            elseif not (app and LastFrame.paint(p, app, x + one, y + one, w - 2 * one, h - title_h, dp(7))) and app then
                local icon = dp(40)
                p:app(app, x + math.floor((w - icon) / 2), y + math.floor((h - title_h - icon) / 2), icon)
            end
            local ty, cross = y + h - title_h, Style.q(1)
            local icon, room = p:beside{ size = 12 }
            if app then p:app(app, x + inset, ty + math.floor((title_h - icon) / 2), icon) end
            local tx = inset + (app and icon + room or 0)
            p:text(Windows.displayTitle(win), x + tx, ty, w - tx - cross, c.text, { size = 12, middle = title_h })
            p:icon("close", x + w + gap - cross + math.floor((cross - dp(14)) / 2), ty + math.floor((title_h - dp(14)) / 2), dp(14))
            p:hit(x + w + gap - cross, ty, cross - gap, title_h, function()
                Windows.putAway(win)
                self:refresh()
            end).closes = win
        end
    end

    --- How much of the page is free above the keyboard.
    local function freeHeight(h)
        local KbdPlace = package.loaded["apps/kos/kbdplace"]
        local place = KbdPlace and KbdPlace.get()
        if not (place and place.visible and place.rect) or place.mode == "floating" then return h end
        if require("ui/dock").isDocked(KbdPlace.keyboard) then return h end
        return math.max(math.floor(h / 4), math.min(h, place.rect.y))
    end

    --- The room for everything: beside a bar at the left and docked windows, above the keyboard.
    function Window:room()
        local area = Style.workArea(self.width, self.height)
        area.h = math.max(1, freeHeight(area.y + area.h) - area.y)
        return area
    end

    function Window:draw(p) Style.withApps(function() self:drawAll(p) end) end

    function Window:drawAll(p)
        local bar_h = self[1] and self[1].height or 0
        local h = self.height - bar_h
        p.bb:blitFrom(Style.wallpaper(self.width, h), p.x, p.y, 0, 0, self.width, h)
        p:hit(0, 0, self.width, h, nil, function()
            local r, at = self.plan.controls, self.held or { x = 0, y = 0 }
            desktopMenu((at.x - p.x - r.x) / r.w, (at.y - p.y - r.y) / math.max(1, r.h))
        end)
        local area = self:room()
        self.drawn_for = area
        local plan = Desktop.plan(area.w, area.h, #require("apps/kos/windows").list, Style.q(1), Focus.hand())
        self.plan = plan
        for _i, r in pairs{ plan.windows or {}, plan.programs, plan.controls, unpack(plan.search) } do
            r.x, r.y = (r.x or 0) + area.x, (r.y or 0) + area.y
        end
        if plan.windows then self:drawWindows(p, plan.windows) end
        for _i, r in ipairs(plan.search) do p:find(r.x, r.y, r.w, r.h, r.side) end -- what is typed on the open keyboard goes there too
        self.programs.apps = Style.apps()
        require("apps/kos/claudeprograms").toDesktop(self.programs.apps)
        local r = plan.programs
        -- the controls stand around the focus, and the programs flow round them
        local size = Style.q(Focus.SIZE)
        local slots, items = Ring.slots(plan.controls, Focus.hand(), Focus.point(), size), Ring.items("home")
        self.controls = slots
        if #slots > 1 then -- Settings stands beside the hand, so it is no program here too (masih, 2027-01-01)
            Ring.fit(items, #slots)
            local apps = {}
            for _i, a in ipairs(self.programs.apps) do if a.id ~= "settings" then apps[#apps + 1] = a end end
            self.programs.apps = apps
        end
        self.programs.taken = function(x, y, w, h_)
            for _i, s in ipairs(plan.search) do
                if x < s.x + s.w and s.x < x + w and y < s.y + s.h and s.y < y + h_ then return true end
            end
            return Focus.blocked(slots, size - 1, 0, x, y, w, h_)
        end
        if not Ring.window then Ring.paint(p, slots, items, function() self:refresh() end) end -- one set on the screen
        Grid.paint(p, r.x, r.y, r.w, r.h, self.programs, { open = Style.open, hold = Style.appMenu, refresh = function() self:refresh() end })
        if self[1] then self[1]:paintTo(p.bb, p.x, p.y + h) end
    end

    function Window:onPanelSwipe(_arg, ges)
        local by = (ges.direction == "west" or ges.direction == "north") and 1 or (ges.direction == "east" or ges.direction == "south") and -1
        if by and Grid.turn(self.programs, by) then
            self:refresh()
        elseif by then -- no more pages there: the list gives way
            local Motion = require("apps/kos/ui/motion")
            Motion.nudge(self.plan.programs, by > 0 and -Motion.give() or Motion.give(), 0)
        end
        return true
    end

    -- A long press also fits the interface to the window (a resize that Android didn't report), then its menu opens.
    function Window:onPanelHold(arg, ges)
        self.held = ges and ges.pos
        require("apps/kos/displayprofiles").rescaleOnHold()
        return Style.panel().onPanelHold(self, arg, ges)
    end

    function Window:refresh() UIManager:setDirty(self, "ui") end
    function Window:setTitle() end -- the launcher sets the clock this way; the taskbar has its own
    function Window:close() UIManager:close(self) end
    function Window:onCloseWidget() if self.on_close then self.on_close() end end
    function Window:onScreenResize()
        if not Style.enabled() then -- switched off while open: show the plain Home
            UIManager:nextTick(function() UIManager:broadcastEvent(Event:new("ShowAppLauncher")) end)
            return
        end
        self.width, self.height = Screen:getWidth(), Screen:getHeight()
        self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
        self:_bar()
        UIManager:setDirty(self, "full")
    end
    Window.onSetDimensions = Window.onScreenResize
    function Window:onWallpaperReady() UIManager:setDirty(self, "ui") end
    -- Windows end above the keyboard and the plain page does not, but this page always does: mostly nothing is new for it.
    function Window:onWorkAreaChanged()
        local a, b = self.drawn_for, self:room()
        if not a or a.x ~= b.x or a.y ~= b.y or a.w ~= b.w or a.h ~= b.h then UIManager:setDirty(self, "ui") end
    end
    function Window:onKeyboardPlacementChanged() UIManager:setDirty(self, "ui") end
    return Window
end

function Desktop.open(on_close)
    local UIManager = require("ui/uimanager")
    local LastFrame = require("apps/kos/lastframe")
    LastFrame.install()
    LastFrame.keepTop() -- what the desktop is about to cover
    local window = windowClass():new{ on_close = on_close }
    UIManager:show(window, "full")
    return window
end

return Desktop
