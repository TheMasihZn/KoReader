--[[--
The desktop of the Windows look, which is Home while that look is on: wallpaper, app icons in columns
from the top left, and the taskbar. The launcher plugin opens it (event ShowAppLauncher).

Programs are shown as their last picture with the icon in the middle.
Tap one to open it; hold its icon to change the icon (apps/kos/iconeditor.lua); hold the name to pin or remove it; hold an empty spot for wallpaper and settings.
A long press on any of these also fits the interface to the size of the window.
The wallpaper is the one chosen in Overview (setting overview_wallpaper), or a drawn one.
Icons that don't fit are left out; every app is in the Start menu.

    Desktop.open(on_close) -> window with close() and refresh(), like an AppWindow
    Desktop.place(w, h, cell_w, cell_h, i)      pure, tested in tools/corridor/winlook_test.lua
]]

local Desktop = {}

--- Pure: where icon number i goes (columns, top to bottom, then right). nil when the desktop is full.
function Desktop.place(w, h, cell_w, cell_h, i)
    local rows = math.max(1, math.floor(h / cell_h))
    local col, row = math.floor((i - 1) / rows), (i - 1) % rows
    if (col + 1) * cell_w > w and col > 0 then return nil end
    return col * cell_w, row * cell_h
end

local Style = require("apps/kos/winstyle")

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
    rows[#rows + 1] = row(pictures and _("Show programs as icons") or _("Show programs as their last picture"), function()
        G_reader_settings:saveSetting("kos_win_pictures", not pictures)
        UIManager:setDirty("all", "full")
    end)
    rows[#rows + 1] = row(_("Open windows"), function() require("apps/kos/windows").showSwitcher() end)
    rows[#rows + 1] = row(_("Turn off the Windows look"), function()
        G_reader_settings:saveSetting("kos_win_look", false)
        UIManager:broadcastEvent(Event:new("ShowAppLauncher"))
    end)
    dialog = require("ui/widget/buttondialog"):new{ title = _("Desktop"), buttons = rows }
    UIManager:show(dialog)
end

local Window
local function windowClass()
    if Window then return Window end
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    Window = Style.panel():extend{ name = "kos_desktop", covers_fullscreen = true, takes_all = true, in_switcher = false,
        flows_around = true } -- the icons make room for a keyboard, so nothing here is bent (apps/kos/lensview.lua)

    function Window:init()
        self.width, self.height = Screen:getWidth(), Screen:getHeight()
        Style.panel().init(self)
        -- the taskbar is a child, so its touches reach it first
        self:_bar()
    end

    function Window:_bar()
        self[1] = require("apps/kos/navbar").enabled() and require("apps/kos/wintaskbar"):new{ width = self.width } or nil
    end

    function Window:draw(p)
        local bar_h = self[1] and self[1].height or 0
        local h = self.height - bar_h
        p.bb:blitFrom(Style.wallpaper(self.width, h), p.x, p.y, 0, 0, self.width, h)
        p:hit(0, 0, self.width, h, nil, desktopMenu)
        local dp = Style.dp
        -- each program as its last picture with the icon in its middle (apps/kos/lastframe.lua), or as its icon alone
        local LastFrame = require("apps/kos/lastframe")
        local pictures = LastFrame.enabled()
        local m, cw, ch, ic, tw, th = dp(8)
        local function size(part) -- of a cell, its icon and its tile; part: 1 is the usual size
            cw, ch, ic = dp(88 * part), dp(92 * part), dp(44 * part)
            tw, th = ic, ic
            if pictures then cw, ch, ic, tw, th = dp(112 * part), dp(136 * part), dp(36 * part), dp(100 * part), dp(100 * part) end
        end
        -- A long press in a corner of the screen asks ALM (apps/kos/almcorner.lua), so the icons, which open their
        -- icon window on a long press, start to the right of that corner.
        local area = Style.workArea(self.width, self.height) -- beside a bar at the left and docked windows
        local zone = require("apps/kos/almcorner").enabled() and G_defaults:readSetting("DTAP_ZONE_TOP_LEFT")
        local apps = Style.apps()
        require("apps/kos/claudeprograms").toDesktop(apps)
        local shown = Style.pick(apps, Style.pins("kos_win_desktop"))
        local KbdPlace = require("apps/kos/kbdplace")
        local keys = KbdPlace.keyRects(KbdPlace.get())
        local left, room_w, room_h
        local look, name_w, free = { size = 14, align = "center", shadow = true }
        local line = p:lineHeight(look)
        for part = 100, 40, -5 do -- smaller until every icon has its place
            size(part / 100)
            left = area.x + m
            if zone then left = math.max(left, math.ceil((zone.x + zone.w) * self.width) + dp(2) - math.floor((cw - ic) / 2)) end
            room_w, room_h = area.x + area.w - left - m, area.h - 2 * m
            name_w = cw - dp(4)
            local lines = 1
            for _, app in ipairs(shown) do if p:measure(app.title, look) > name_w and app.title:find(" ") then lines = 2 end end
            ch = math.max(ch, th + dp(12) + lines * line + dp(4)) -- a name on two lines stays above the row below it
            free = #keys > 0 and require("apps/kos/flowaround").grid({ x = left, y = area.y + m, w = room_w, h = room_h }, cw, ch, keys, #shown)
            if #shown == 0 or free and free[#shown] or not free and Desktop.place(room_w, room_h, cw, ch, #shown) then break end
        end
        for i, app in ipairs(shown) do
            local x, y
            if free then
                if not free[i] then break end
                x, y = free[i][1], free[i][2]
            else
                x, y = Desktop.place(room_w, room_h, cw, ch, i)
                if not x then break end
                x, y = x + left, y + area.y + m
            end
            local ix, iy = x + math.floor((cw - ic) / 2), y + dp(8) + math.floor((th - ic) / 2)
            if pictures then
                local tx, ty, r = x + math.floor((cw - tw) / 2), y + dp(8), dp(8)
                if not LastFrame.paint(p, app, tx, ty, tw, th, r) then p:round(tx, ty, tw, th, r, p.c.card) end
                -- a rim in the colour of an empty tile keeps the icon apart from the picture
                local rim = dp(2)
                p:round(ix - rim, iy - rim, ic + 2 * rim, ic + 2 * rim, dp(9), p.c.card)
            end
            p:app(app, ix, iy, ic)
            p:name(app.title, x + dp(2), y + th + dp(12), name_w, { 255, 255, 255 }, look)
            p:hit(x, y, cw, ch, function() Style.open(app) end, function() Style.appMenu(app) end)
            -- hold the picture itself: change it; hold the name: the app's menu
            p:hit(ix, iy, ic, ic, function() Style.open(app) end, function()
                require("apps/kos/appicons").editApp(app, function() Style.appMenu(app) end)
            end)
        end
        if self[1] then self[1]:paintTo(p.bb, p.x, p.y + h) end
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
            UIManager:nextTick(function() UIManager:broadcastEvent(require("ui/event"):new("ShowAppLauncher")) end)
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
