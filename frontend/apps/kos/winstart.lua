--[[--
The Windows 11 Start menu: a card above the taskbar with a search field, the apps as a grid (Pinned)
or as an A to Z list (All), and power at the bottom. Swipe or use the arrows to change page.
Tap outside to close. Hold an icon to change it, hold the name to pin it to the taskbar or the desktop.

    Start.toggle(), Start.isOpen(), Start.close(), Start.open(on_pick)
    Start.grid(w, h, cell_w, cell_h, count)     pure, tested in tools/corridor/winlook_test.lua
]]

local Start = {}

--- Pure: how many cells fit and how many pages that makes.
function Start.grid(w, h, cell_w, cell_h, count)
    local cols = math.max(1, math.floor(w / cell_w))
    local rows = math.max(1, math.floor(h / cell_h))
    return { cols = cols, rows = rows, per_page = cols * rows, pages = math.max(1, math.ceil(count / (cols * rows))) }
end

local Style = require("apps/kos/winstyle")
local instance

function Start.isOpen() return instance ~= nil end

function Start.close()
    if instance then require("ui/uimanager"):close(instance) end
end

function Start.powerMenu()
    local Device = require("device")
    local Dispatcher = require("dispatcher")
    local UIManager = require("ui/uimanager")
    local _ = require("gettext")
    local dialog
    local rows = {}
    local function add(text, action)
        rows[#rows + 1] = {{ text = text, align = "left", callback = function()
            UIManager:close(dialog)
            Dispatcher:execute({ [action] = true })
        end }}
    end
    if Device:canSuspend() then add(_("Sleep"), "suspend") end
    if Device:canRestart() then add(_("Restart UniOS"), "restart") end
    add(_("Close UniOS"), "exit")
    dialog = require("ui/widget/buttondialog"):new{ title = _("Power"), buttons = rows }
    UIManager:show(dialog)
end

--- Programs as a grid (or, with menu.all, as a list) in the room `inner` x `room` at `left`, `top`; the page dots stand at
-- `nav_y`. `menu` keeps apps, page, pages and has open(app), hold(app), turn(by). Also used by apps/kos/appdrawer.lua.
function Start.paintApps(menu, p, left, top, inner, room, nav_y, nav_h, apps, cell_w, cell_h)
    local dp, c = Style.dp, p.c
    apps, cell_w, cell_h = apps or menu.apps, cell_w or dp(84), cell_h or dp(82)
    local g = Start.grid(inner, room, cell_w, cell_h, #apps)
    menu.pages = g.pages
    menu.page = math.min(menu.page, g.pages)
    cell_w = math.floor(inner / g.cols)
    for i = 1, g.per_page do
        local app = apps[(menu.page - 1) * g.per_page + i]
        if not app then break end
        local col, row = (i - 1) % g.cols, math.floor((i - 1) / g.cols)
        if menu.all then row, col = (i - 1) % g.rows, math.floor((i - 1) / g.rows) end -- lists read downwards
        local cx, cy = left + col * cell_w, top + row * cell_h
        local ix, iy, is
        if menu.all then
            local ic = dp(26)
            ix, iy, is = cx + dp(4), cy + math.floor((cell_h - ic) / 2), ic
            p:text(app.title, cx + dp(40), cy, cell_w - dp(46), c.text, { size = 14, middle = cell_h })
        else
            local ic = dp(36)
            ix, iy, is = cx + math.floor((cell_w - ic) / 2), cy + dp(8), ic
            p:name(app.title, cx + dp(3), cy + dp(48), cell_w - dp(6), c.text, { size = 12, align = "center" })
        end
        p:hit(cx, cy, cell_w, cell_h, function() menu:open(app) end, function() menu:hold(app) end)
        p:app(app, ix, iy, is)
        p:hit(ix, iy, is, is, function() menu:open(app) end, function() -- hold the picture itself: change it
            if menu == instance then Start.close() end
            require("apps/kos/appicons").editApp(app, function() Style.appMenu(app) end)
        end)
    end

    -- pages
    if g.pages > 1 then
        local ny, ic = nav_y, dp(16)
        local dot = dp(6)
        local step = dp(14)
        local dx = left + math.floor((inner - (g.pages - 1) * step - dot) / 2)
        for i = 1, g.pages do
            p:round(dx + (i - 1) * step, ny + math.floor((nav_h - dot) / 2), dot, dot, math.floor(dot / 2), i == menu.page and c.accent or c.stroke)
        end
        local lx, rx = dx - dp(30), dx + (g.pages - 1) * step + dot + dp(14)
        if menu.page > 1 then p:icon("left", lx, ny + math.floor((nav_h - ic) / 2), ic) end
        if menu.page < g.pages then p:icon("right", rx, ny + math.floor((nav_h - ic) / 2), ic) end
        p:hit(lx - dp(24), ny - dp(4), dp(48), nav_h + dp(8), function() menu:turn(-1) end)
        p:hit(rx - dp(8), ny - dp(4), dp(48), nav_h + dp(8), function() menu:turn(1) end)
    end
end

local Menu
local function menuClass()
    if Menu then return Menu end
    local Device = require("device")
    local Screen = Device.screen
    local UIManager = require("ui/uimanager")
    local _ = require("gettext")
    -- `takes_all`: a touch anywhere is ours, so nothing behind the menu reacts
    Menu = Style.panel():extend{ takes_all = true, page = 1, all = false, onPanelSwipe = function() end }

    function Menu:init()
        self.width, self.height = Screen:getWidth(), Screen:getHeight()
        if Device:hasKeys() then self.key_events = { Close = { { Device.input.group.Back } } } end
        Style.panel().init(self)
        self.apps = Style.apps()
    end

    function Menu:turn(by)
        local page = math.max(1, math.min(self.pages or 1, self.page + by))
        if page ~= self.page then
            self.page = page
            UIManager:setDirty(self, "ui")
        else -- no more pages there: the menu gives way
            local Motion = require("apps/kos/ui/motion")
            Motion.nudge(self.card, by > 0 and -Motion.give() or Motion.give(), 0)
        end
    end

    function Menu:onPanelSwipe(_arg, ges)
        if ges.direction == "west" or ges.direction == "north" then self:turn(1)
        elseif ges.direction == "east" or ges.direction == "south" then self:turn(-1) end
        return true
    end

    function Menu:open(app)
        local pick = self.on_pick or Style.open
        Start.close()
        pick(app)
    end

    function Menu:hold(app)
        Style.appMenu(app, function(opened) if opened then Start.close() end end)
    end

    function Menu:draw(p)
        local dp, c = Style.dp, p.c
        local bar_h = require("apps/kos/wintaskbar").heightInWindow()
        local gap = dp(10)
        local w = math.min(self.width - 2 * gap, dp(560))
        local h = math.min(self.height - bar_h - 2 * gap, dp(600))
        local x, y = math.floor((self.width - w) / 2), self.height - bar_h - gap - h
        local pad, foot = dp(24), dp(54)
        if w < dp(360) then pad = dp(14) end
        local inner = w - 2 * pad

        -- the window itself is as large as the screen, to close on a touch beside the card; this is what one sees
        self.card = { x = x, y = y, w = w, h = h }
        p:hit(0, 0, self.width, self.height - bar_h, Start.close)
        p:card(x, y, w, h, dp(8), c.card, c.stroke, true)
        p:hit(x, y, w, h) -- the card itself: nothing to press, but it doesn't close the menu

        -- search field
        local sy, sh = y + dp(20), dp(36)
        p:card(x + pad, sy, inner, sh, math.floor(sh / 2), c.field, c.stroke)
        p:icon("search", x + pad + dp(12), sy + math.floor((sh - dp(16)) / 2), dp(16))
        p:text(_("Search for apps and files"), x + pad + dp(38), sy, inner - dp(50), c.text2, { size = 14, middle = sh })
        p:hit(x + pad, sy, inner, sh, function()
            Start.close()
            require("apps/kos/usearch").show()
        end)

        -- heading, and the button that switches between the two views
        local hy, hh = sy + sh + dp(16), dp(28)
        p:text(self.all and _("All apps") or _("Pinned"), x + pad + dp(4), hy, inner / 2, c.text, { size = 15, bold = true, middle = hh })
        local bw = dp(76)
        p:card(x + w - pad - bw, hy, bw, hh, dp(4), c.field, c.stroke)
        p:text(self.all and _("Back") or _("All"), x + w - pad - bw, hy, bw, c.text, { size = 13, align = "center", middle = hh })
        p:hit(x + w - pad - bw, hy - dp(6), bw, hh + dp(12), function()
            self.all, self.page = not self.all, 1
            UIManager:setDirty(self, "ui")
        end)

        -- apps
        local top = hy + hh + dp(12)
        local nav_h = dp(34)
        local room = y + h - foot - nav_h - top
        local apps, cell_w, cell_h = self.apps
        if self.all then
            apps = {}
            for i, a in ipairs(self.apps) do apps[i] = a end
            table.sort(apps, function(a, b) return tostring(a.title):lower() < tostring(b.title):lower() end)
            cell_w, cell_h = inner > dp(420) and inner / 2 or inner, dp(40)
        end
        Start.paintApps(self, p, x + pad, top, inner, room, y + h - foot - nav_h, nav_h, apps, cell_w, cell_h)

        -- footer: who, settings, power
        local fy, b, ic = y + h - foot, math.max(1, dp(1)), dp(20)
        p:round(x + b, fy, w - 2 * b, foot - b, dp(7), c.footer)
        p:rect(x + b, fy, w - 2 * b, dp(8), c.footer)
        p:rect(x + b, fy, w - 2 * b, b, c.stroke)
        p:icon("user", x + pad, fy + math.floor((foot - dp(24)) / 2), dp(24))
        p:text("UniOS", x + pad + dp(34), fy, inner / 2, c.text, { size = 14, middle = foot })
        local px = x + w - pad - ic
        p:icon("power", px, fy + math.floor((foot - ic) / 2), ic)
        p:hit(px - dp(12), fy, ic + dp(24), foot, function() Start.close(); Start.powerMenu() end)
        px = px - dp(44)
        p:icon("settings", px, fy + math.floor((foot - ic) / 2), ic)
        p:hit(px - dp(12), fy, ic + dp(24), foot, function()
            for _i, a in ipairs(self.apps) do if a.id == "settings" then return self:open(a) end end
        end)
    end

    function Menu:onClose() Start.close() return true end
    function Menu:onScreenResize() Start.close() end
    function Menu:onSetDimensions() Start.close() end
    function Menu:onCloseWidget()
        instance = nil
        UIManager:setDirty(nil, "ui")
    end
    -- The taskbar stays usable while the menu is open: a touch there closes the menu and goes through.
    function Menu:_touch(ges, kind)
        if ges.pos.y >= self.height - require("apps/kos/wintaskbar").heightInWindow() then
            local start_tap = kind == "tap"
            UIManager:nextTick(function()
                Start.close()
                Start.skip_toggle = start_tap
                UIManager:sendEvent(require("ui/event"):new("Gesture", ges))
                Start.skip_toggle = nil
            end)
            return true
        end
        return Style.panel()._touch(self, ges, kind)
    end
    return Menu
end

function Start.toggle()
    if instance then return Start.close() end
    if Start.skip_toggle then return end -- this tap on the Start button has just closed the menu
    Start.open()
end

--- `on_pick(app)`: what a tap on a program does instead of opening it as from the taskbar.
function Start.open(on_pick)
    Start.close()
    local UIManager = require("ui/uimanager")
    instance = menuClass():new{ on_pick = on_pick }
    UIManager:show(instance)
    UIManager:setDirty("all", "ui")
end

return Start
