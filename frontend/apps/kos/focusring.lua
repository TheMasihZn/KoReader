-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The controls of UniOS around the focus (apps/kos/ui/focus.lua): on Home they always stand there, elsewhere the button beside
Back on the bar opens them around the finger, over the page and beside the keyboard, never over its keys. There is one set
on the screen: while it is open, Home leaves out its own (masih, 2027-01-01).

    Ring.items(where)              "home" or "over": { { id, text, icon | icon_file, on, tap(refresh), hold }, … }, nearest first
    Ring.slots(area, hand, point, size) pure: the places on Home, so that the programs keep most of the page
    Ring.paint(p, slots, items, refresh)
    Ring.rooms(area, blocks)       pure: the largest rectangles of the area that none of the blocks touches
    Ring.beside(area, blocks, x, y, size, pad, hand, need)   pure: the places next to the keyboard, as near to the hand as can be
    Ring.fit(items, places)        pure: Settings is always among those that are shown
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

local function openApp(id, how)
    local Style = require("apps/kos/winstyle")
    for _i, app in ipairs(Style.apps()) do if app.id == id then return Style[how or "open"](app) end end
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
    add{ id = "settings", text = _("Settings"), icon = "settings", tap = function() openApp("settings") end, hold = function() openApp("settings", "appMenu") end }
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

function Ring.rooms(area, blocks)
    local xs, ys = { area.x, area.x + area.w }, { area.y, area.y + area.h }
    for _i, b in ipairs(blocks) do
        for _j, x in ipairs{ b.x, b.x + b.w } do if x > area.x and x < area.x + area.w then xs[#xs + 1] = x end end
        for _j, y in ipairs{ b.y, b.y + b.h } do if y > area.y and y < area.y + area.h then ys[#ys + 1] = y end end
    end
    local free, out = {}, {}
    for _i, x0 in ipairs(xs) do for _j, x1 in ipairs(xs) do for _k, y0 in ipairs(ys) do for _l, y1 in ipairs(ys) do
        local ok = x0 < x1 and y0 < y1
        for _m, b in ipairs(blocks) do ok = ok and (x1 <= b.x or b.x + b.w <= x0 or y1 <= b.y or b.y + b.h <= y0) end
        if ok then free[#free + 1] = { x = x0, y = y0, w = x1 - x0, h = y1 - y0 } end
    end end end end
    for i, a in ipairs(free) do
        local whole = true -- not a part of another one
        for j, b in ipairs(free) do
            local inside = a.x >= b.x and a.y >= b.y and a.x + a.w <= b.x + b.w and a.y + a.h <= b.y + b.h
            local same = inside and a.w == b.w and a.h == b.h
            if i ~= j and inside and (not same or j < i) then whole = false break end
        end
        if whole then out[#out + 1] = a end
    end
    return out
end

--- Settings always has a place: with more items than places it stands at least before "All".
function Ring.fit(items, places)
    for i = math.max(2, places), #items do
        if items[i].id == "settings" then table.insert(items, places > 1 and places - 1 or i, table.remove(items, i)) break end
    end
    return items
end

--- The nearest room with `need` places, else the one with the most. Two rings at most; the rest waits behind "All".
function Ring.beside(area, blocks, x, y, size, pad, hand, need)
    local best, most, near
    local side = hand == "right" and area.x + area.w or hand == "left" and area.x or x
    for _i, r in ipairs(Ring.rooms(area, blocks)) do
        r = { x = r.x + pad, y = r.y + pad, w = r.w - 2 * pad, h = r.h - 2 * pad }
        if r.w >= size and r.h >= size then
            local slots = Focus.place(r, hand, { (x - r.x) / r.w, (y - r.y) / r.h }, size, 0, 60)
            for i = #slots, 1, -1 do if slots[i].ring > 2 then table.remove(slots, i) end end
            local count, far = math.min(#slots, need), (slots[1].x - side) ^ 2 + (slots[1].y - y) ^ 2
            if not best or count > most or count == most and far < near then best, most, near = slots, count, far end
        end
    end
    return best or {}
end

--- Where keys are: a split keyboard with its middle, where the small picture and the user's own keys stand.
local function keys()
    local place = require("apps/kos/kbdplace").get()
    if not (place.visible and place.rect) then return {} end
    if place.mode == "apart" and place.halves then return { place.halves.left, place.halves.right, place.gap } end
    return { place.rect }
end

--- Home has the same controls: it paints itself again when they open over it and when they are gone.
local function home()
    local UIManager = require("ui/uimanager")
    for _i, e in ipairs(UIManager._window_stack) do
        if e.widget.name == "kos_desktop" then UIManager:setDirty(e.widget, "ui") end
    end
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
    local size, gap = Style.q(Focus.SIZE), Style.pad()
    local area = { x = 0, y = 0, w = w, h = h - require("apps/kos/navbar").height() }
    local items = Ring.items("over")
    local slots = Ring.beside(area, keys(), x, y, size, gap, Focus.hand(), math.min(#items, 6))
    if #slots == 0 then return items.all.tap() end -- no room beside the keys: the page with all of them
    Ring.fit(items, #slots)
    local x0, y0, x1, y1 = w, h, 0, 0
    for _i, s in ipairs(slots) do
        x0, y0 = math.min(x0, s.x - size / 2 - gap), math.min(y0, s.y - size / 2 - gap)
        x1, y1 = math.max(x1, s.x + size / 2 + gap), math.max(y1, s.y + size / 2 + gap)
    end
    x0, y0, x1, y1 = math.ceil(x0), math.ceil(y0), math.floor(x1), math.floor(y1) -- inwards: not a pixel over the keys
    local region = Geom:new{ x = x0, y = y0, w = x1 - x0, h = y1 - y0 } -- only this is painted
    local Window = Style.panel():extend{ name = "kos_focus_ring", modal = true, takes_all = true }
    function Window:draw(p)
        p:round(region.x, region.y, region.w, region.h, Style.dp(20), p.c.bar) -- one ground under all of them
        p:hit(0, 0, w, h, Ring.close)
        p:hit(region.x, region.y, region.w, region.h, function() end)
        Ring.paint(p, slots, items, function() UIManager:setDirty("all", "ui") end)
    end
    function Window:onClose() Ring.close() return true end
    function Window:onCloseWidget() Ring.window = nil home() end
    Ring.window = Window:new{ width = w, height = h, region = region }
    UIManager:show(Ring.window, "ui", region)
    home()
end

return Ring
