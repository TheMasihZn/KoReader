-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- One step further out than the overview of the endless table: its round surface with the central timeline around it (apps/kos/wallring.lua).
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
-- a timeline of our own: three chats, the third hangs outside
local dir = require("apps/kos/qfractal").here() .. "/snapshots"
os.execute("rm -rf '" .. dir .. "' && mkdir -p '" .. dir .. "'")
for i, name in ipairs{ "one", "two", "three" } do
    local f = io.open(dir .. "/" .. name .. ".csv", "w")
    f:write("time,speaker,text\n")
    for k = 1, 12 do f:write(("2026-12-%02d %02d:%02d,%s,A message long enough to need more than one row beside the disk: chat %s number %d\n"):format(3 * i + math.floor(k / 5), 8 + k, 7 * i, k % 2 == 0 and "claude" or "masih", name, k)) end
    f:close()
end
log("folder:", dir)
local T = require("apps/kos/centraltimeline")
T.save(dir, { ["one.csv"] = "tied", one = "tied", two = "tied", ["two.csv"] = "tied", three = "loose", ["three.csv"] = "loose" })
local function strand(loose)
    for _i, s in ipairs(T.shape(T.join(T.load(dir))).strands) do if s.loose == loose then return s end end
end
local Wall, Ring = require("apps/kos/wall"), require("apps/kos/wallring")
local wall
local function two(name, from, to)
    local x, y = wall.dimen.x + wall.W / 2, wall.dimen.y + wall.H * 0.4
    send("touch", x, y, { time = 1e12 })
    for i = 1, 4 do send(i < 4 and (to < from and "inward_pan" or "outward_pan") or name, x, y, { time = 1e12 + i * 4e5, start_span = from, span = from + (to - from) * i / 4, distance = 50 }) end
end
local steps = {
    function() Registry:launch(Registry.app("dice")) end,
    function() Wall.button() wall = Wall.current wall:_still() end,
    function()
        check(wall.over and not wall.outside, "the overview")
        local W, H = wall.W, wall.H
        two("pinch", 400, 100)
        check(wall.far and not wall.outside, "closed: first as far away as the whole table")
        two("pinch", 400, 200)
        check(wall.outside and wall.over and wall.ring, "closed once more: one looks outward")
        check(not wall.full and #wall.sheets == 1, "nothing was closed by that")
        shot("outside")
        local o = wall.ring
        check(o.x - o.R >= 0 and o.x + o.R <= W and o.y - o.R >= 0 and o.y + o.R <= H, "the whole disk is on the page")
        for _i, c in ipairs(wall.corners) do check((c.x - o.x) ^ 2 + (c.y - o.y) ^ 2 >= (c.r + o.R) ^ 2, "not over the ball of controls") end
        local inside, icons = true, 0
        for _i, i in ipairs(wall:_icons()) do
            icons = icons + 1
            for a = -1, 1, 2 do for b = -1, 1, 2 do if (i.x + a * i.icon / 2 - o.x) ^ 2 + (i.y + b * i.icon / 2 - o.y) ^ 2 > (o.r + 1) ^ 2 then inside = false end end end
        end
        check(inside and icons > 40, "every icon is on the round surface: " .. icons)
        local r = wall:_rect(wall.sheets[1].id)
        check((math.max(math.abs(r.x - o.x), math.abs(r.x + r.w - o.x))) ^ 2 + (math.max(math.abs(r.y - o.y), math.abs(r.y + r.h - o.y))) ^ 2 <= (o.r + 1) ^ 2, "the program too")
        local S, worst = Ring.surface(o, 900), 0
        for i = 1, 19 do for j = 1, 19 do
            local u, v = i * 45, j * 45
            local a, b = S.toSource(S.forward(u, v))
            worst = math.max(worst, math.abs(a - u), math.abs(b - v))
        end end
        check(worst < 1e-6, "there and back is the same place")
        -- a drag moves the table under the finger
        local s0, t0 = wall.s, wall.t
        local x, y = wall.dimen.x + o.x + 0.5 * o.r, wall.dimen.y + o.y - 0.5 * o.r
        send("touch", x, y)
        for i = 1, 4 do send("pan", x - 10 * i, y + 8 * i, { start_pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, relative = { x = -10 * i, y = 8 * i } }) end
        send("pan_release", x - 40, y + 32)
        check(wall.s ~= s0 and wall.t ~= t0 and wall.outside, "a drag turns the surface below the disk")
        do
            local b, a = strand(true), strand(false)
            check(a and b, "one tied in, one hangs outside")
            local function on(px, py) return wall.dimen.x + o.x + px * o.r, wall.dimen.y + o.y + py * o.r end
            local kx, ky = on(a.knots[2].x, a.knots[2].y)
            send("tap", kx, ky)
            check(Ring.said and (Ring.said.message.text or ""):find("A message", 1, true), "a tap on a knot: its message")
            shot("message")
            send("tap", kx, ky)
            check(not Ring.said, "and again: gone")
            send("tap", on((b.knots[5].x + b.knots[6].x) / 2, (b.knots[5].y + b.knots[6].y) / 2))
            check(not strand(true), "a tap on a loose strand ties it in, and that is kept")
            local clock = os.clock()
            wall.moving = true
            for i = 1, 10 do wall:_go(wall.s + 5, wall.t + 3) wall:_paint() end
            wall.moving = nil
            log("a step of a drag:", math.floor((os.clock() - clock) * 100 + 0.5), "ms")
            shot("tied")
        end
        two("spread", 200, 400)
        check(wall.over and not wall.outside and not wall.full, "opened: the overview again")
        wall:out()
        check(wall.outside and wall.zooming, "the mark on the ball leads there too, zooming out")
        wall:_still()
        wall:back()
        check(not wall.outside and wall.over, "back: one level in")
        wall:out() wall:_still()
        wall:snap(wall.sheets[1])
        check(wall.full and not wall.outside, "a program opens from there")
        Wall.button() wall:_still()
        check(wall.over and not wall.outside, "and comes back to the overview")
    end,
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
