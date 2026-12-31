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
if not REAL then -- a timeline of the agreed form: a trunk that does not quite meet itself, one strand tied in, one that hangs outside
    local T, saved = {}, nil
    package.loaded["apps/kos/centraltimeline"] = T
    T.saved = function() return saved end
    function T.load() return { { id = "a", title = "A" }, { id = "b", title = "B" } }, { a = "tied", b = "loose" } end
    function T.save(_dir, state) saved = state.b end
    function T.join(chats, state) return { chats = chats, state = state } end
    function T.shape(line)
        local s = { trunk = {}, strands = {}, inner = 1.1, outer = 1.6 }
        local function at(a, r) return r * math.sin(a), -r * math.cos(a) end
        for i = 2, 298 do local a = i * math.pi / 150 s.trunk[#s.trunk + 1], s.trunk[#s.trunk + 2] = at(a, 1.3 + 0.02 * math.sin(9 * a)) end
        for i, chat in ipairs(line.chats) do
            local loose = line.state[chat.id] == "loose"
            local o = { chat = chat, loose = loose, points = {}, knots = {} }
            for k = 0, 80 do
                local z = k / 80
                local x, y = at(i * 1.5 + z * 1.2, 1.3 + (loose and 0.24 or 0.2 * math.sin(math.pi * z)))
                o.points[#o.points + 1], o.points[#o.points + 2] = x, y
                if k % 20 == 10 then o.knots[#o.knots + 1] = { x = x, y = y, message = { who = "masih", time = 1798740000, text = "A message that is long enough to need more than one row beside the disk, number " .. k } } end
            end
            if line.state[chat.id] ~= "pruned" then s.strands[#s.strands + 1] = o end
        end
        return s
    end
    function T.hit(shape, x, y)
        local best
        local function look(a, b, o) local d = math.sqrt((a - x) ^ 2 + (b - y) ^ 2) if not best or d < best.distance - 1e-9 then o.distance = d best = o end end
        for _i, s in ipairs(shape.strands) do
            for _j, k in ipairs(s.knots) do look(k.x, k.y, { strand = s, knot = k }) end
            for j = 1, #s.points, 2 do look(s.points[j], s.points[j + 1], { strand = s }) end
        end
        return best
    end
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
        if not REAL then
            local T = require("apps/kos/centraltimeline")
            local function strand(i) return T.shape(T.join(T.load())).strands[i] end
            local b, a = strand(2), strand(1)
            local function on(px, py) return wall.dimen.x + o.x + px * o.r, wall.dimen.y + o.y + py * o.r end
            local kx, ky = on(a.knots[2].x, a.knots[2].y)
            send("tap", kx, ky)
            check(Ring.said and Ring.said.who == "masih", "a tap on a knot: its message")
            shot("message")
            send("tap", kx, ky)
            check(not Ring.said, "and again: gone")
            send("tap", on(b.points[81], b.points[82]))
            check(T.saved() == "tied", "a tap on a loose strand ties it in: " .. tostring(T.saved()))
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
