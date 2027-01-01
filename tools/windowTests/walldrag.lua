-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What is carried on the endless table makes the rest give way while the finger still moves, as on Android's home screen (masih, 2027-01-01 18:16).
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Windows, Registry, Corridor, Style = require("apps/kos/windows"), require("apps/kos/appregistry"), require("apps/kos/corridor"), require("apps/kos/winstyle")
require("apps/kos/scaling").install(Device) -- as on Android
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
Device.hasKeys = function() return true end
Device.hasEinkScreen = function() return false end
require("document/credocument").getEPubCFIFromXPointer = function() end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function pos(x, y) return Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 } end
local function send(ges, x, y, more)
    local g = { ges = ges, pos = pos(x, y), time = require("ui/time").now() }
    for k, v in pairs(more or {}) do g[k] = v end
    UIManager:sendEvent(Event:new("Gesture", g))
end
local function drag(x, y, X, Y, steps)
    send("touch", x, y)
    for i = 1, steps or 5 do send("pan", x + (X - x) * i / (steps or 5), y + (Y - y) * i / (steps or 5), { start_pos = pos(x, y), relative = { x = X - x, y = Y - y } }) UIManager:forceRePaint() end
    send("pan_release", X, Y, { start_pos = pos(x, y) })
end
local wall
local function ms(fn, times) local clock = require("ui/time") local t = clock.now() for _ = 1, times do fn() end return clock.to_ms(clock.now() - t) / times end
local function on(p, x, y) local X, Y = wall:_spot(p, x * p.zoom, y * p.zoom) return X + wall.dimen.x, Y + wall.dimen.y end
local function bar(p, fromRight) -- a place on the line below a sheet
    local w = math.floor(p.w * p.zoom)
    local X, Y = wall:_spot(p, fromRight and w or 0, math.floor(p.h * p.zoom) + Style.q(0.5))
    return X + wall.dimen.x + (fromRight and -(fromRight - 0.5) * Style.q(1) * (p.pin and p.pin.k or 1) or 1.5 * Style.q(1)), Y + wall.dimen.y
end
local function icon(id)
    local i = wall.of[id]
    local s, t = wall.wall:place(i)
    local W = require("apps/kos/ui/wallmap").wrap
    local x, y = wall.view.to(W(s - wall.s, wall.wall.S), W(t - wall.t, wall.wall.T))
    return x + wall.dimen.x, y + wall.dimen.y
end


local function at(name) for i, o in ipairs(wall.items) do if o.name == name then return i end end end
local function place(i) for _i, o in ipairs(wall:_icons()) do if o.i == i then return o.x + wall.dimen.x, o.y + wall.dimen.y end end end
local function apart(what) -- no icon on the landing place
    local o = wall:_rect("landing")
    check(o, what .. ": there is a landing place") if not o then return end
    local n = 0
    for _i, c in ipairs(wall:_icons()) do local r = c.icon / 2 if not c.half and c.x + r > o.x + 1 and c.x - r < o.x + o.w - 1 and c.y + r > o.y + 1 and c.y - r < o.y + o.h - 1 then n = n + 1 end end
    check(n == 0, what .. ": " .. n .. " icons on it")
end
local function cells() local o = {} for _i, c in ipairs(wall:_icons()) do o[c.it.name] = math.floor(c.x) .. "," .. math.floor(c.y) end return o end
local function moved(a, b) local n = 0 for k, v in pairs(b) do if a[k] and a[k] ~= v then n = n + 1 end end return n end
local one, two, x, y, X, Y, was, p, order
local steps = {
    function() Registry:launch(Registry.app("wall")) end,
    function() wall = require("apps/kos/wall").current require("apps/kos/ui/focus").setHand("right") wall:show("dice", true) wall:show("energy", true) wall.over = true wall:_gather() wall:_changed() end,
    function() -- an icon
        local near = {}
        for _i, o in ipairs(wall:_icons()) do if not o.half and o.icon > 20 and o.x > 60 and o.y > 60 and o.x < wall.W - 60 and o.y < wall.H - 60 and wall:_at(o.x, o.y).i == o.i then near[#near + 1] = o end end
        check(#near > 4, "icons to carry: " .. #near)
        table.sort(near, function(a, b) return a.icon > b.icon end)
        one, two = near[1].it, near[2].it
        was, order = at(one.name), at(two.name)
        x, y = place(was) X, Y = place(order)
        send("touch", x, y) send("hold", x, y)
        check(wall.aloft and wall.aloft.it == one, "a long press lifts it")
        for i = 1, 6 do send("hold_pan", x + (X - x) * i / 6, y + (Y - y) * i / 6, { start_pos = pos(x, y) }) UIManager:forceRePaint() end
        check(at(one.name) == order and at(two.name) == was, "the one under the finger gave way before it was let go: " .. at(one.name) .. " " .. at(two.name) .. " / " .. was .. " " .. order)
        shot("icon")
        send("hold_pan", x, y, { start_pos = pos(x, y) })
        check(at(two.name) == order, "farther on it goes back")
        send("hold_pan", X, Y, { start_pos = pos(x, y) }) send("hold_release", X, Y, { start_pos = pos(x, y) })
        check(not wall.aloft and at(one.name) == order, "let go, it stays there")
        wall:_items()
        check(at(one.name) == order and at(two.name) == was, "and keeps its place")
        wall:back(true)
        check(at(one.name) == was, "a step back")
        local menu, real = nil, wall._itemMenu
        wall._itemMenu = function(_w, it) menu = it end
        x, y = place(was) send("touch", x, y) send("hold", x, y) send("hold_release", x, y)
        wall._itemMenu = real
        check(menu == wall.items[was], "let go in its place: its menu")
    end,
    function() -- a program by its bar
        for _i, o in ipairs(wall.sheets) do if o.app == "dice" then p = o end end
        wall:_go(wall.by[p.id].s, wall.by[p.id].t) wall:_changed() -- its bar is not at the rim
        x, y = bar(p)
        was = cells()
        X, Y = x < Screen:getWidth() / 2 and x + wall.W * 0.35 or x - wall.W * 0.35, y > Screen:getHeight() / 2 and y - wall.H * 0.3 or y + wall.H * 0.3
        send("touch", x, y)
        for i = 1, 5 do send("pan", x + (X - x) * i / 5, y + (Y - y) * i / 5, { start_pos = pos(x, y) }) UIManager:forceRePaint() end end,
    function() check(wall.carried == p, "it is carried") apart("carried") check(moved(was, cells()) > 2, "icons gave way: " .. moved(was, cells())) shot("sheet")
        log("a step of a carried program", tostring(wall.gave), "s") was = cells()
        local o = wall.by.landing was.c, was.r = o.c, o.r
        send("pan_release", X, Y, { start_pos = pos(x, y) })
        check(not wall.carried and p.c == was.c and p.r == was.r, "it lies where it was shown: " .. p.c .. "," .. p.r .. " / " .. was.c .. "," .. was.r)
        was.c, was.r = nil, nil end,
    function() local n = 0 for _i, o in ipairs(wall.wall.sheets) do if o.id == "landing" then n = n + 1 end end check(n == 0, "nothing of it is left")
        check(moved(was, cells()) < 12, "nothing else moved when it was let go: " .. moved(was, cells())) shot("put") end,
    function() -- a pinned icon: the table bends around it while it goes
        wall.pins[1] = { app = "settings", x = wall.W * 0.3, y = wall.H * 0.3, size = math.floor(Style.q(1) * 1.1) } wall:_changed()
        was = cells() x, y = wall.pins[1].x + wall.dimen.x, wall.pins[1].y + wall.dimen.y X, Y = x + wall.W * 0.3, y + wall.H * 0.3
        send("touch", x, y) for i = 1, 5 do send("pan", x + (X - x) * i / 5, y + (Y - y) * i / 5, { start_pos = pos(x, y) }) UIManager:forceRePaint() end end,
    function() check(wall.quick and moved(was, cells()) > 4, "the others went aside: " .. moved(was, cells())) shot("pin") log("a step of something pinned", tostring(wall.gave), "s, its icons", ms(function() wall.drawn = nil wall:_icons() end, 3), "ms, without the small ones", ms(function() local f = wall._fill wall._fill = function() end wall.drawn = nil wall:_icons() wall._fill = f end, 3), "ms")
        wall.drawn = nil
        send("pan_release", X, Y, { start_pos = pos(x, y) }) check(not wall.quick, "exact again at rest") end,
}
local i = 0
local function nextStep()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL step", i, tostring(err)) failed = failed + 1 end
    UIManager:scheduleIn(1, nextStep)
end
nextStep()
