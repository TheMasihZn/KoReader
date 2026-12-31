-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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
-- Start.instance: the open menu; each corridor has its own (apps/kos/corridor.lua)

function Start.isOpen() return Start.instance ~= nil end

function Start.close()
    if Start.instance then require("ui/uimanager"):close(Start.instance) end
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

--- All programs from A to Z, in the room `inner` x `room` at `left`, `top`; the page dots stand at `nav_y`.
-- `menu` keeps page and pages and has open(app), hold(app), turn(by). The list in groups is apps/kos/programgrid.lua.
local function paintList(menu, p, left, top, inner, room, nav_y, nav_h)
    local dp, c = Style.dp, p.c
    local apps = {}
    for i, a in ipairs(menu.apps) do apps[i] = a end
    table.sort(apps, function(a, b) return tostring(a.title):lower() < tostring(b.title):lower() end)
    local cell_w, cell_h = inner > dp(420) and inner / 2 or inner, dp(40)
    local g = Start.grid(inner, room, cell_w, cell_h, #apps)
    menu.pages = g.pages
    menu.page = math.min(menu.page, g.pages)
    cell_w = math.floor(inner / g.cols)
    for i = 1, g.per_page do
        local app = apps[(menu.page - 1) * g.per_page + i]
        if not app then break end
        local row, col = (i - 1) % g.rows, math.floor((i - 1) / g.rows) -- it reads downwards
        local cx, cy = left + col * cell_w, top + row * cell_h
        local is, gap = p:beside{ size = 14 }
        is = math.max(is, dp(26)) -- the picture of a program stays large enough to know it by
        local ix, iy = cx + dp(4), cy + math.floor((cell_h - is) / 2)
        p:text(app.title, ix + is + gap, cy, cell_w - dp(10) - is - gap, c.text, { size = 14, middle = cell_h })
        p:hit(cx, cy, cell_w, cell_h, function() menu:open(app) end, function() menu:hold(app) end)
        p:app(app, ix, iy, is)
        p:hit(ix, iy, is, is, function() menu:open(app) end, function() -- hold the picture itself: change it
            Start.close()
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
        local wall = package.loaded["apps/kos/wall"]
        wall = wall and wall.inFront()
        local pick = self.on_pick or wall and function(a) wall:show(a.id) end or Style.open -- on the endless table: in its place there
        Start.close()
        pick(app)
    end

    function Menu:hold(app)
        Style.appMenu(app, function(opened) if opened then Start.close() end end)
    end

    function Menu:draw(p)
        local dp, c = Style.dp, p.c
        local bar_h = require("apps/kos/wintaskbar").heightInWindow()
        local gap = 2 * Style.pad()
        local pad, foot = 0, Style.q(1)
        local w = math.min(14, 2 * math.floor(self.width / Style.q(2))) * Style.q(1) -- whole columns
        local h = math.min(15, math.floor((self.height - bar_h - 2 * gap) / Style.q(1))) * Style.q(1)
        local Lines = require("apps/kos/ui/grid")
        local x, y = Lines.near((self.width - w) / 2), Lines.down(self.height - bar_h - gap - h)
        local inner = w - 2 * pad

        -- the window itself is as large as the screen, to close on a touch beside the card; this is what one sees
        self.card = { x = x, y = y, w = w, h = h }
        p:hit(0, 0, self.width, self.height - bar_h, Start.close)
        p:round(x, y, w, h, dp(8), c.card)
        p:hit(x, y, w, h) -- the card itself: nothing to press, but it doesn't close the menu

        -- two rows: search on the side of the hand, the button that switches between the two views beside it, the heading
        local q, edge = Style.q, Style.pad()
        local hh, fw, bw = q(2), q(4), q(2)
        local left = require("apps/kos/ui/focus").hand() == "left"
        local fx = left and x + pad or x + w - pad - fw
        local bx = left and fx + fw or fx - bw
        p:find(fx, y, fw, hh, left and "left" or "right", function()
            Start.close()
            require("apps/kos/usearch").show()
        end)
        local by, bh = y + math.floor(q(1) / 2) + edge, q(1) - 2 * edge
        p:round(bx + edge, by, bw - 2 * edge, bh, math.floor(bh / 2), c.field)
        p:text(self.all and _("Back") or _("All"), bx + edge, by, bw - 2 * edge, c.text, { size = 14, align = "center", middle = bh })
        p:hit(bx, y, bw, hh, function()
            local wall = not self.on_pick and require("apps/kos/appregistry").app("wall")
            if wall then -- all of them, and the program that opens, on one page: the endless table (apps/kos/wall.lua)
                Start.close()
                return Style.open(wall)
            end
            self.all, self.page = not self.all, 1
            UIManager:setDirty(self, "ui")
        end)
        local tx = left and bx + bw or x + Style.inset()
        local tw, look = left and x + w - Style.inset() - tx or bx - edge - tx, { size = 15, bold = true, align = left and "right" or "left", middle = bh }
        if p:measure(_("Programs"), look) <= tw then p:text(_("Programs"), tx, by, tw, c.text, look) end -- whole or not at all

        -- apps
        local top = y + hh
        local nav_h = Style.q(1)
        local room = y + h - foot - nav_h - top
        if self.all then
            paintList(self, p, x + pad, top, inner, room, y + h - foot - nav_h, nav_h)
        else
            require("apps/kos/programgrid").paint(p, x + pad, top, inner, room + nav_h, self, {
                open = function(app) self:open(app) end, hold = function(app) self:hold(app) end,
                refresh = function() UIManager:setDirty(self, "ui") end })
        end

        -- footer: who, settings, power
        local fy, ic = y + h - foot, dp(20)
        p:labelled("user", "UniOS", x + Style.inset(), fy, math.floor(inner / 2), foot, c.text, { size = 14 })
        local px = x + w - Style.q(1) + math.floor((Style.q(1) - ic) / 2)
        p:icon("power", px, fy + math.floor((foot - ic) / 2), ic)
        p:hit(px - math.floor((foot - ic) / 2), fy, foot, foot, function() Start.close(); Start.powerMenu() end)
        px = px - foot
        p:icon("settings", px, fy + math.floor((foot - ic) / 2), ic)
        p:hit(px - math.floor((foot - ic) / 2), fy, foot, foot, function()
            for _i, a in ipairs(self.apps) do if a.id == "settings" then return self:open(a) end end
        end)
    end

    function Menu:onClose() Start.close() return true end
    function Menu:onScreenResize() Start.close() end
    function Menu:onSetDimensions() Start.close() end
    function Menu:onCloseWidget()
        Start.instance = nil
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
    if Start.instance then return Start.close() end
    if Start.skip_toggle then return end -- this tap on the Start button has just closed the menu
    Start.open()
end

--- `on_pick(app)`: what a tap on a program does instead of opening it as from the taskbar.
function Start.open(on_pick)
    Start.close()
    local UIManager = require("ui/uimanager")
    Start.instance = menuClass():new{ on_pick = on_pick }
    UIManager:show(Start.instance)
    UIManager:setDirty("all", "ui")
end

return Start
