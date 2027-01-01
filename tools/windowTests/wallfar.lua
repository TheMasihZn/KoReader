-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Zooming out in the overview: the radius of the black hole grows, all things get smaller and nearer to each other (masih, 2027-01-01 13:49).
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Event, Geom, Screen = require("ui/event"), require("ui/geometry"), Device.screen
local Registry, Style = require("apps/kos/appregistry"), require("apps/kos/winstyle")
require("apps/kos/scaling").install(Device)
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("kos_wall_own", false)
Device.hasEinkScreen = function() return false end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local function send(ges, x, y, more)
    local g = { ges = ges, pos = Geom:new{ x = x, y = y, w = 0, h = 0 } }
    for k, v in pairs(more or {}) do g[k] = v end
    UIManager:sendEvent(Event:new("Gesture", g))
end
local Wall = require("apps/kos/wall")
local wall, clock = nil, 1e12
local function two(from, to, slow)
    local x, y = wall.dimen.x + wall.W / 2, wall.dimen.y + wall.H * 0.4
    clock = clock + 1e7
    send("touch", x, y, { time = clock })
    for i = 1, 4 do
        clock = clock + 5e5
        send(i < 4 and (to < from and "inward_pan" or "outward_pan") or (to < from and "pinch" or "spread"), x, y, { time = clock, start_span = from, span = from + (to - from) * i / 4, distance = 50 })
    end
end
local function state()
    local sum, n, least, free = 0, 0, 1 / 0, 0
    local list = wall:_icons()
    for _i, o in ipairs(list) do sum, n = sum + o.icon, n + 1 if o.icon >= 12 then free = free + 1 end least = math.min(least, o.icon) end
    for i, a in ipairs(list) do for j = i + 1, #list do
        local b = list[j]
        local d = (a.icon + b.icon) / 2 - 2
        if math.abs(a.x - b.x) < d and math.abs(a.y - b.y) < d then check(false, "two icons lie on each other") end
    end end
    local at = wall.by.hole
    local r = wall.hole.n * wall.cell / 2
    local x0 = wall.view.to(-r, 0)
    local x1 = wall.view.to(r, 0)
    local st = { z = wall.far or 1, hole = (x1 - x0) / 2, cells = wall.hole.n, icons = n, seen = free, mean = sum / n, least = least, large = list[1] and math.max(unpack((function() local t = {} for i, o in ipairs(list) do t[i] = o.icon end return t end)())) }
    log(("z %.2f most %.2f hole %d cells radius %d px, icons %d, of 12 px and more %d, mean %.1f least %d largest %d; table %d x %d cells of %d, page %d x %d"):format(st.z, wall:_farthest(), st.cells, st.hole, st.icons, st.seen, st.mean, st.least, st.large, wall.wall.cols, wall.wall.rows, wall.cell, wall.W, wall.H))
    for _i, at in ipairs(wall.wall.sheets) do
        local o = wall:_rect(at.id)
        check(o.x > -1 and o.y > -1 and o.x + o.w < wall.W + 1 and o.y + o.h < wall.H + 1, "whole on the page: " .. tostring(at.id))
    end
    return st
end
local a, b, c
local steps = {
    function() Registry:launch(Registry.app("dice")) end,
    function() Wall.button() wall = Wall.current wall:_still() wall:show("modules", true) wall:_gather() wall:_changed() end,
    function() a = state() shot("1") two(400, 400 / (1 + (wall:_farthest() - 1) * 0.6)) b = state() shot("2") end,
    function()
        check(b.z > 1.2 and b.hole > a.hole and b.large <= a.large, "closed a little: the radius grows, all gets smaller")
        if b.z <= 0.9 * wall:_farthest() then two(400, 100) end
        c = state()
        check(not wall.outside, "still on the table") check(c.hole >= b.hole and c.large <= b.large and c.seen >= a.seen, "farther: a larger radius, more is seen")
        check(math.abs(c.z - wall:_farthest()) < 0.01, "as far as the whole table")
        for _i, p in ipairs(wall.sheets) do check(wall.live[p.id] ~= nil, "open ones are loaded: " .. tostring(p.app)) end
        shot("3")
    end,
    function() shot("4") local p = wall.sheets[1] local o = wall:_rect(p.id) send("tap", wall.dimen.x + o.x + o.w / 2, wall.dimen.y + o.y + o.h / 3) end,
    function() check(wall.full == wall.sheets[1].id, "a tap opens what is small too") wall:detach() end,
    function() check(wall.over and wall.far, "and back as far away as before") two(400, 200) check(wall.outside, "once more from there: one looks outward") end,
    function() two(200, 400) check(not wall.outside and wall.over and wall.far, "opened: as before") two(100, 110 * wall.far) check(not wall.far and wall.over, "opened all the way: near again") state() shot("5") end,
    function() two(200, 400) check(not wall.over, "opened again: into the table") end,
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
