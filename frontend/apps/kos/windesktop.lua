--[[--
Home of UniOS while the Windows look is on: one page that holds everything there is to do. From top to bottom:

    the open windows, as cards with their last picture   tap: go there; the cross: close; Arrange: side by side, desktops …
    the programs in their groups                         apps/kos/programgrid.lua
    the most used switches of Quick settings             in the user's own order; All opens the rest
    search, settings, power                              the last row, nearest to the thumb

Nothing stays empty: without open windows their row isn't there and the programs get its room. On a screen that is much
wider than high, windows and switches stand at the left and the programs at the right.
Hold a program for its menu, hold an empty spot for wallpaper and settings. A long press also fits the interface to
the size of the window. The launcher plugin opens this page (event ShowAppLauncher).

    Desktop.open(on_close) -> window with close() and refresh(), like an AppWindow
    Desktop.plan(w, h, windows, dp)             pure: the parts and their rectangles, tested in tools/corridor/winlook_test.lua
    Desktop.cards(w, count, least, most, gap)   pure: how many cards, and how wide
]]

local Desktop = {}

--- Pure: where the parts go on a page of w x h. dp(n) = n units in pixels. Each is { x, y, w, h }; windows is nil without any,
-- switches is nil on a page that is too low for them.
function Desktop.plan(w, h, windows, dp)
    local pad, gap = dp(12), dp(10)
    local foot, row, cards = dp(44), dp(68), dp(154)
    local wide = w > 1.2 * h and w >= dp(560)
    local out = { wide = wide }
    local x, right = pad, w - pad
    if wide then
        local side = math.floor((w - 3 * pad) * 0.36)
        local top = pad
        if windows > 0 then
            out.windows = { x = pad, y = top, w = side, h = math.min(cards, h - 2 * pad) }
            top = top + out.windows.h + gap
        end
        if h - pad - top >= row then out.switches = { x = pad, y = top, w = side, h = h - pad - top } end
        x = pad + side + pad
    end
    out.search = { x = x, y = h - pad - foot, w = right - x, h = foot }
    local top, bottom = pad, out.search.y - gap
    if not wide then
        if windows > 0 then
            out.windows = { x = x, y = top, w = right - x, h = cards }
            top = top + cards + gap
        end
        if bottom - top >= row + dp(150) then
            out.switches = { x = x, y = bottom - row, w = right - x, h = row }
            bottom = bottom - row - gap
        end
    end
    out.programs = { x = x, y = top, w = right - x, h = math.max(0, bottom - top) }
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

local function desktopMenu()
    local UIManager = require("ui/uimanager")
    local Event = require("ui/event")
    local _ = require("gettext")
    local dialog
    local function row(text, fn)
        return {{ text = text, align = "left", callback = function() UIManager:close(dialog); fn() end }}
    end
    local rows = {
        row(_("Change wallpaper"), function()
            local overview = require("pluginloader"):getPluginInstance("overview")
            if overview then overview:chooseWallpaper() end
        end),
    }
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
    rows[#rows + 1] = row(_("Open windows"), function() require("apps/kos/windows").showSwitcher() end)
    rows[#rows + 1] = row(_("Turn off the Windows look"), function()
        G_reader_settings:saveSetting("kos_win_look", false)
        UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
    end)
    dialog = require("ui/widget/buttondialog"):new{ title = _("Home"), buttons = rows }
    UIManager:show(dialog)
end

--- The switches of Quick settings, in the user's order, and what a tap does. nil while that plugin is off.
local function switches()
    local plugin = require("pluginloader"):getPluginInstance("quicktoggles")
    return plugin and plugin:switches()
end

local Window
local function windowClass()
    if Window then return Window end
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local Event = require("ui/event")
    local QuickTiles = require("apps/kos/quicktiles")
    local _ = require("gettext")
    Window = Style.panel():extend{ name = "kos_desktop", covers_fullscreen = true, takes_all = true, in_switcher = false,
        onPanelSwipe = function() end } -- replaced below: init looks whether there is one

    function Window:init()
        self.width, self.height = Screen:getWidth(), Screen:getHeight()
        self.programs = { page = 1 }
        self.quick = switches()
        Style.panel().init(self)
        -- the taskbar is a child, so its touches reach it first
        self:_bar()
    end

    function Window:_bar()
        self[1] = require("apps/kos/navbar").enabled() and require("apps/kos/wintaskbar"):new{ width = self.width } or nil
    end

    local function openQuick()
        for _i, app in ipairs(Style.apps()) do if app.id == "quicktoggles" then return Style.open(app) end end
    end

    --- The open windows, the newest first.
    function Window:drawWindows(p, r)
        local Windows = require("apps/kos/windows")
        local LastFrame = require("apps/kos/lastframe")
        local dp, c = Style.dp, p.c
        local head, gap = dp(26), dp(8)
        local count = #Windows.list
        p:text(_("Open windows"), r.x + dp(4), r.y, r.w - dp(100), c.text2, { size = 13, bold = true, middle = head })
        p:text(_("Arrange"), r.x, r.y, r.w - dp(4), c.accent, { size = 13, align = "right", middle = head })
        p:hit(r.x + r.w - dp(90), r.y - dp(6), dp(90), head + dp(8), Windows.showSwitcher)
        local shown, w, more = Desktop.cards(r.w, count, dp(104), dp(200), gap)
        local y, h, title_h = r.y + head, r.h - head, dp(34)
        for i = 1, shown do
            local x = r.x + (i - 1) * (w + gap)
            p:card(x, y, w, h, dp(8), c.card, c.stroke)
            if more and i == shown then
                p:text("+" .. count - shown + 1, x, y, w, c.text, { size = 20, align = "center", middle = h })
                p:hit(x, y, w, h, Windows.showSwitcher)
                break
            end
            local win = Windows.list[count + 1 - i]
            local app = win.kos_app
            p:hit(x, y, w, h, function() Windows.raise(win) end, function() Windows.windowMenu(win) end).opens = win
            local one = math.max(1, dp(1))
            if not (app and LastFrame.paint(p, app, x + one, y + one, w - 2 * one, h - title_h, dp(7))) and app then
                local icon = dp(40)
                p:app(app, x + math.floor((w - icon) / 2), y + math.floor((h - title_h - icon) / 2), icon)
            end
            local ty, icon, cross = y + h - title_h, dp(18), dp(34)
            if app then p:app(app, x + dp(8), ty + math.floor((title_h - icon) / 2), icon) end
            local tx = app and dp(32) or dp(8)
            p:text(Windows.displayTitle(win), x + tx, ty, w - tx - cross, c.text, { size = 12, middle = title_h })
            p:icon("close", x + w - cross + math.floor((cross - dp(14)) / 2), ty + math.floor((title_h - dp(14)) / 2), dp(14))
            p:hit(x + w - cross, ty, cross, title_h, function()
                Windows.putAway(win)
                self:refresh()
            end).closes = win
        end
    end

    --- The switches as round buttons with their names below; the last one opens all of them.
    function Window:drawSwitches(p, r)
        if not self.quick then return end
        local dp, c = Style.dp, p.c
        local row, round, icon = dp(68), dp(42), dp(22)
        local tiles, ctx = self.quick.tiles, self.quick.ctx
        local cols = math.max(2, math.floor(r.w / dp(Grid.CELL)))
        local rows = math.max(1, math.floor(r.h / row))
        local n = math.min(cols * rows - 1, #tiles)
        rows = math.ceil((n + 1) / cols)
        local w = math.floor(r.w / cols)
        for i = 1, n + 1 do
            local tile = i <= n and tiles[i]
            local on = tile and QuickTiles.state(tile, ctx).active
            local x, y = r.x + (i - 1) % cols * w, r.y + math.floor((i - 1) / cols) * row
            local bx = x + math.floor((w - round) / 2)
            p:round(bx, y, round, round, math.floor(round / 2), on and c.on or c.card)
            local file = tile and (tile.icon_file or "resources/icons/mdlight/" .. (tile.icon or "kos.qs.plugin") .. ".svg")
            local ix, iy = bx + math.floor((round - icon) / 2), y + math.floor((round - icon) / 2)
            if file then Style.paintIcon(p.bb, file, p.x + ix, p.y + iy, icon) else p:icon("more", ix, iy, icon) end
            p:text(tile and _(tile.title) or _("All"), x + dp(1), y + round + dp(3), w - dp(2), c.text, { size = 11, align = "center" })
            if tile then
                p:hit(x, y, w, row, function()
                    self.quick.tap(tile, function() self:refresh() end)
                end, function() self.quick.hold(tile) end)
            else
                p:hit(x, y, w, row, openQuick)
            end
        end
    end

    --- The last row: search over everything, settings, power.
    function Window:drawSearch(p, r)
        local dp, c = Style.dp, p.c
        local cell, icon = dp(44), dp(20)
        local w = r.w - 2 * cell - dp(4)
        p:card(r.x, r.y, w, r.h, math.floor(r.h / 2), c.field, c.stroke)
        p:icon("search", r.x + dp(16), r.y + math.floor((r.h - dp(18)) / 2), dp(18))
        p:text(_("Search"), r.x + dp(44), r.y, w - dp(58), c.text2, { size = 14, middle = r.h })
        p:hit(r.x, r.y, w, r.h, function() require("apps/kos/usearch").show() end)
        local x, y = r.x + r.w - 2 * cell, r.y + math.floor((r.h - icon) / 2)
        p:icon("settings", x + math.floor((cell - icon) / 2), y, icon)
        p:hit(x, r.y, cell, r.h, function()
            for _i, app in ipairs(Style.apps()) do if app.id == "settings" then return Style.open(app) end end
        end)
        p:icon("power", x + cell + math.floor((cell - icon) / 2), y, icon)
        p:hit(x + cell, r.y, cell, r.h, require("apps/kos/winstart").powerMenu)
    end

    function Window:draw(p)
        local bar_h = self[1] and self[1].height or 0
        local h = self.height - bar_h
        p.bb:blitFrom(Style.wallpaper(self.width, h), p.x, p.y, 0, 0, self.width, h)
        p:hit(0, 0, self.width, h, nil, desktopMenu)
        local area = Style.workArea(self.width, self.height) -- beside a bar at the left and docked windows
        local plan = Desktop.plan(area.w, area.h, #require("apps/kos/windows").list, Style.dp)
        self.plan = plan
        for _i, name in ipairs{ "windows", "switches", "search", "programs" } do
            local r = plan[name]
            if r then r.x, r.y = r.x + area.x, r.y + area.y end
        end
        if plan.windows then self:drawWindows(p, plan.windows) end
        if plan.switches then self:drawSwitches(p, plan.switches) end
        self:drawSearch(p, plan.search)
        self.programs.apps = Style.apps()
        require("apps/kos/claudeprograms").toDesktop(self.programs.apps)
        local r = plan.programs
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
    function Window:onWorkAreaChanged() UIManager:setDirty(self, "ui") end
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
