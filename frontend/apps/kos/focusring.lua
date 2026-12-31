-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The controls of UniOS around the focus (apps/kos/ui/focus.lua): on Home they always stand there, elsewhere the button beside
Back on the bar opens them around the finger, over the page.

    Ring.items(where)              "home" or "over": { { id, text, icon | icon_file, on, tap(refresh), hold }, … }, nearest first
    Ring.slots(area, hand, point, size) pure: the places on Home, so that the programs keep most of the page
    Ring.paint(p, slots, items, refresh)
    Ring.open(x, y), Ring.close()  the controls around a point of the screen
]]

local Focus = require("apps/kos/ui/focus")

local Ring = {}

--- Pure: the places on a part of a page: whole rings, at most three, that take at most three quarters of the shorter
-- side (on a low, wide page they stand in a row instead) and 40 % of the room, so that the programs keep the most.
function Ring.slots(area, hand, point, size)
    if area.h < size then return {} end -- no room above the search
    local rings = math.max(0, math.min(3, math.floor((0.75 * math.min(area.w, area.h) - size) / size)))
    if area.w >= 3 * area.h then rings = 3 end -- a low page: they stand in a row
    local all = Focus.place(area, hand, point, size, 0, 60)
    for most = rings, 0, -1 do
        local out = {}
        for _i, s in ipairs(all) do if s.ring <= most then out[#out + 1] = s end end
        if most == 0 or #out * size * size <= 0.4 * area.w * area.h then return out end
    end
end

local function openApp(id)
    local Style = require("apps/kos/winstyle")
    for _i, app in ipairs(Style.apps()) do if app.id == id then return Style.open(app) end end
end

local HAND = { right = "Right hand", left = "Left hand", both = "Both hands" }

function Ring.items(where)
    local _ = require("gettext")
    local by, ids = {}, {}
    local function add(item) by[item.id] = item ids[#ids + 1] = item.id end
    if where == "over" then
        local StartPage = require("apps/kos/startpage")
        add{ id = "back", text = _("Back"), icon = "back", tap = StartPage.back }
        add{ id = "home", text = _("Home"), icon = "home", tap = StartPage.toggle }
    end
    local voice = require("apps/kos/wintaskbar").voice
    if voice and voice.shown() then add{ id = "speak", text = _("Speak"), icon = "mic", tap = voice.tap } end
    local Rest = require("apps/kos/restkeyboard")
    add{ id = "keyboard", text = _("Keyboard"), icon = "kbd.docked", on = Rest.wanted(), tap = Rest.toggle }
    if where == "over" then add{ id = "search", text = _("Search"), icon = "search", tap = function() require("apps/kos/usearch").show() end } end
    add{ id = "windows", text = _("Windows"), icon = "tasks", tap = function() require("apps/kos/windows").showSwitcher() end }
    add{ id = "settings", text = _("Settings"), icon = "settings", tap = function() openApp("settings") end }
    add{ id = "hand", text = _(HAND[Focus.hand()]), icon = "swap", tap = Focus.nextHand }
    local plugin = require("pluginloader"):getPluginInstance("quicktoggles")
    local quick = plugin and plugin:switches()
    for _i, tile in ipairs(quick and quick.tiles or {}) do
        local function state() return require("apps/kos/quicktiles").state(tile, quick.ctx).active end
        add{ id = "tile." .. tile.id, text = _(tile.title), on = state(), state = state,
            icon_file = tile.icon_file or "resources/icons/mdlight/" .. (tile.icon or "kos.qs.plugin") .. ".svg",
            tap = function(refresh) quick.tap(tile, refresh) end, hold = function() quick.hold(tile) end }
    end
    add{ id = "power", text = _("Power"), icon = "power", tap = function() require("apps/kos/winstart").powerMenu() end }
    local out = {}
    for _i, id in ipairs(Focus.order(where, ids)) do out[#out + 1] = by[id] end
    out.all = { id = "all", text = _("All"), icon = "more", tap = function() openApp("quicktoggles") end }
    return out
end

--- The items on their places. When there are more items than places, the last place opens all of them.
function Ring.paint(p, slots, items, refresh)
    local panel = p.panel
    local Style = require("apps/kos/winstyle")
    local dp, c = Style.dp, p.c
    local size, round, icon = Style.q(Focus.SIZE), Style.q(1), Style.q(1) / 2
    for i, slot in ipairs(slots) do
        local item = i == #slots and #items >= i and items.all or items[i]
        if not item then break end
        local x, y = math.floor(slot.x - size / 2 + 0.5), math.floor(slot.y - size / 2 + 0.5) + 2 * Style.pad()
        local bx = x + math.floor((size - round) / 2)
        local function button(q)
            q:round(bx, y, round, round, math.floor(round / 2), c.off) -- flat: no disc; what is on has its icon in the primary colour
            local ix, iy = bx + math.floor((round - icon) / 2), y + math.floor((round - icon) / 2)
            if item.icon_file then Style.paintIcon(q.bb, item.icon_file, q.x + ix, q.y + iy, icon, item.on and c.accent) else q:icon(item.icon, ix, iy, icon, item.on and c.accent) end
        end
        button(p)
        p:text(item.text, x, y + round + dp(1), size, c.text, { size = 10, align = "center", middle = dp(15) })
        -- squares that touch, never overlap: also where two controls stand diagonally to each other
        local reach = Style.whole(size / math.sqrt(2))
        p:hit(math.floor(slot.x - reach / 2), math.floor(slot.y - reach / 2), reach, reach, function()
            Focus.press(item.id)
            if Ring.window then Ring.close() end
            item.tap(item.state and function() -- a switch: only its own button is painted again
                item.on = item.state()
                local screen = require("device").screen
                if panel ~= require("ui/uimanager"):getTopmostVisibleWidget() then return refresh() end
                button(Style.painter(screen.bb, p.x, p.y, panel))
                require("ui/uimanager"):setDirty(nil, "ui", require("ui/geometry"):new{ x = p.x + bx, y = p.y + y, w = round, h = round })
            end or refresh)
        end, item.hold).control = item.id
    end
    Ring.circles(p, slots, math.min(#slots, #items + 1))
end

--- The circles around the hand on which the controls stand (masih, 2026-12-31), as fine as the lines of the grid.
function Ring.circles(p, slots, count)
    local Style, Grid = require("apps/kos/winstyle"), require("apps/kos/ui/grid")
    local where = require("apps/kos/subscreen").where()
    local dx = p.x + (where and where.x or 0)
    local dy = p.y + (where and where.y or 0) + 2 * Style.pad() + Style.q(1) / 2 - Style.q(Focus.SIZE) / 2 -- the icon stands above its word
    local centres, on = {}, {}
    for i = 1, count do if slots[i].ring == 0 then centres[#centres + 1] = slots[i] end end
    for i = 1, count do
        local s, c, d = slots[i], nil, math.huge
        for k, m in ipairs(centres) do local far = math.sqrt((s.x - m.x) ^ 2 + (s.y - m.y) ^ 2) if far < d then c, d = k, far end end
        if c and s.ring > 0 then
            local id = c .. "." .. s.ring
            on[id] = on[id] or { c = centres[c], r = d }
            table.insert(on[id], { s.x + dx, s.y + dy })
        end
    end
    for c = 1, 2 do for n = 1, 8 do
        local id = c .. "." .. n
        local l = on[id]
        if l then Grid.circle("hand" .. id, l.c.x + dx, l.c.y + dy, l.r, l) else Grid.always("hand" .. id) end
    end end
end

function Ring.close()
    if Ring.window then require("ui/uimanager"):close(Ring.window, "ui", Ring.window.region) end
end

--- Around a point of the screen. A tap beside the controls takes them away again.
function Ring.open(x, y)
    if Ring.window then return Ring.close() end
    local Style = require("apps/kos/winstyle")
    local Screen, UIManager = require("device").screen, require("ui/uimanager")
    local Geom = require("ui/geometry")
    local w, h = Screen:getWidth(), Screen:getHeight()
    local size, gap, pad = Style.q(Focus.SIZE), Style.pad(), Style.pad()
    local area = { x = pad, y = pad, w = w - 2 * pad, h = h - 2 * pad - require("apps/kos/navbar").height() }
    local items = Ring.items("over")
    local slots = Focus.place(area, Focus.hand(), { (x - area.x) / area.w, (y - area.y) / area.h }, size, 0, 60)
    for i = #slots, 1, -1 do if slots[i].ring > 2 then table.remove(slots, i) end end -- the rest waits behind "All"
    local x0, y0, x1, y1 = w, h, 0, 0
    for _i, s in ipairs(slots) do
        x0, y0 = math.min(x0, s.x - size / 2 - gap), math.min(y0, s.y - size / 2 - gap)
        x1, y1 = math.max(x1, s.x + size / 2 + gap), math.max(y1, s.y + size / 2 + gap)
    end
    local region = Geom:new{ x = math.floor(x0), y = math.floor(y0), w = math.ceil(x1 - x0), h = math.ceil(y1 - y0) } -- only this is painted
    local Window = Style.panel():extend{ name = "kos_focus_ring", modal = true, takes_all = true }
    function Window:draw(p)
        p:round(region.x, region.y, region.w, region.h, Style.dp(20), p.c.bar) -- one ground under all of them
        p:hit(0, 0, w, h, Ring.close)
        p:hit(region.x, region.y, region.w, region.h, function() end)
        Ring.paint(p, slots, items, function() UIManager:setDirty("all", "ui") end)
    end
    function Window:onClose() Ring.close() return true end
    function Window:onCloseWidget() Ring.window = nil end
    Ring.window = Window:new{ width = w, height = h, region = region }
    UIManager:show(Ring.window, "ui", region)
end

return Ring
