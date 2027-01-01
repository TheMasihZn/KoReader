-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The drawn thumb area: its shape, the ring around it, what a touch means, the likeness of characters.
package.path = "frontend/?.lua;" .. package.path
local S, T, MC = require("apps/kos/thumbshape"), require("apps/kos/thumbtouch"), require("apps/kos/magiccharset")
do -- the thumb turned once round its joint near the lower right corner: everything between the arc and the joint is its place
    local W, H, arc, round = 720, 1600, {}, {}
    for i = 0, 30 do local a = math.pi * (1.02 + 0.44 * i / 30) arc[#arc + 1] = { 700 + 500 * math.cos(a), 1560 + 500 * math.sin(a) + i % 3 } end
    for i = 0, 40 do local a = 2 * math.pi * i / 40 round[#round + 1] = { 500 + 150 * math.cos(a), 1300 + 180 * math.sin(a) } end
    local shape = S.smooth(assert(S.swept(arc, W, H), "an arc is a place"))
    assert(S.contains(shape, 600, 1450) and S.contains(shape, 400, 1300) and not S.contains(shape, 250, 1100), "inside its arc")
    assert(not S.swept(round, W, H), "a line around a place is taken as it is")
    assert(not S.swept({ { 1, 1 }, { 2, 2 }, { 3, 3 }, { 4, 4 }, { 5, 5 }, { 6, 6 } }, W, H), "a straight line is no arc")
end

local function lasso(cx, cy, rx, ry, over)
    local p = {}
    for i = 0, 140 do
        local a = 2 * math.pi * i / 140 * (over or 1)
        p[#p + 1] = { cx + (rx + 9 * math.sin(i * 2.1)) * math.cos(a), cy + (ry + 9 * math.cos(i * 1.7)) * math.sin(a) }
    end
    return p
end
---- shape
local shape = S.smooth(lasso(600, 1500, 250, 300))
assert(#shape == S.N)
local b = S.bounds(shape)
assert(math.abs(b.x - 350) < 20 and math.abs(b.w - 500) < 30 and math.abs(b.h - 600) < 30, b.x .. " " .. b.w .. " " .. b.h)
assert(S.contains(shape, 600, 1500) and not S.contains(shape, 370, 1220) and not S.contains(shape, 600, 1100))
local twice = S.smooth(lasso(600, 1500, 250, 300, 1.2)) -- the end goes over the beginning
assert(S.contains(twice, 600, 1500) and S.contains(twice, 800, 1560), "drawn over itself stays whole")
assert(#S.spans(shape, 1500) == 1 and #S.spans(shape, 10) == 0)
assert(#S.smooth({}) == 0 and #S.smooth({ { 5, 5 }, { 5, 5 } }) == 0, "a dot is no area")
-- unfolded: same corner, same size; a smaller screen: shrunk into it
local to = S.bounds(S.toScreen(shape, { w = 904, h = 2316 }, { w = 1812, h = 2176 }))
assert(math.abs(to.w - b.w) <= 1 and math.abs((1812 - to.x) - (904 - b.x)) <= 1 and math.abs((2176 - to.y) - (2316 - b.y)) <= 1)
to = S.bounds(S.toScreen(shape, { w = 904, h = 2316 }, { w = 300, h = 300 }))
assert(to.x >= 0 and to.y >= 0 and to.x + to.w <= 301 and to.y + to.h <= 301)
to = S.bounds(S.into(shape, { x = 100, y = 50, w = 400, h = 200 }))
assert(to.y >= 49 and to.h <= 202 and math.abs((to.x + to.w / 2) - 300) < 2)
---- ring: inside the room, clear of the shape and of each other
local function ringOk(sh, sizes, room, gap)
    local places = S.ring(sh, sizes, room, gap)
    for i, r in ipairs(places) do
        assert(r.w == sizes[i][1] and r.h == sizes[i][2], "a button is never smaller than what is in it")
        assert(r.x >= room.x and r.y >= room.y and r.x + r.w <= room.x + room.w and r.y + r.h <= room.y + room.h, "in the room")
        for x = r.x, r.x + r.w, 6 do for y = r.y, r.y + r.h, 6 do assert(not S.contains(sh, x, y), "beside the area") end end
        for j = 1, i - 1 do
            local o = places[j]
            assert(r.x >= o.x + o.w or o.x >= r.x + r.w or r.y >= o.y + o.h or o.y >= r.y + r.h, "apart")
        end
    end
    return places
end
local sizes = {}
for i = 1, 10 do sizes[i] = { 90 + i * 11, 80 } end
local room = { x = 0, y = 0, w = 904, h = 2316 }
assert(#ringOk(shape, sizes, room, 12) == 10, "all ten around a free area")
local corner = S.smooth(lasso(700, 2050, 240, 280)) -- the right thumb, partly at the edges
local places = ringOk(corner, sizes, room, 12)
assert(#places >= 5, "in the corner: " .. #places)
assert(places[1].y > places[3].y, "starts where the ring comes onto the screen, then goes up")
assert(#S.ring({ { 5, 5 }, { 895, 5 }, { 895, 2310 }, { 5, 2310 } }, sizes, room, 12) == 0, "no room, no buttons")

---- touch
local cfg = { rest = 12, dead = 8, reach = 90, top = 1600 }
local log, known
local function on(what, a, c)
    if what == "nudge" then
        local l = log[#log]
        if type(l) == "table" then l[1], l[2] = l[1] + a, l[2] + c else log[#log + 1] = { a, c } end
        return
    end
    log[#log + 1] = what .. ((what == "stroke" or what == "pause") and #a > 0 and "" or a ~= nil and ":" .. tostring(a) or "")
        .. (what == "fire" and c and "+" or "")
    if what == "pause" then return known end
end
local function where(x, y) if x < 300 and y < 300 then return "area" elseif y > 320 and y < 400 then return math.floor(x / 100) + 1 end end
local m = T.new(cfg, on, where)
local function run(steps, k)
    log, known = {}, k
    local t = 0
    for _, s in ipairs(steps) do
        local what, x, y, ms = s[1], s[2], s[3], s[4] or 8
        if what == "down" then assert(m:down(t, x, y))
        elseif what == "to" then local x0, y0 = m.x, m.y for i = 1, 20 do t = t + ms m:move(t, x0 + (x - x0) * i / 20, y0 + (y - y0) * i / 20) end
        elseif what == "rest" then for _ = 1, x / 16 do t = t + 16 m:tick(t) end
        elseif what == "up" then t = t + 5 m:up(t) end
    end
    local out = {}
    for i, l in ipairs(log) do out[i] = type(l) == "table" and "nudge" or l end
    return table.concat(out, " ")
end
assert(run{ { "down", 50, 50 }, { "rest", 80 }, { "up" } } == "tap:50 over")
assert(run{ { "down", 50, 50 }, { "to", 200, 200 }, { "to", 50, 200 }, { "up" } } == "stroke over")
assert(run{ { "down", 50, 50 }, { "to", 200, 200, 60 }, { "up" } } == "stroke over", "a slow stroke has no pause in it")
assert(run({ { "down", 50, 50 }, { "to", 200, 200 }, { "rest", 600 }, { "to", 50, 200 }, { "up" } }, false) == "pause stroke over",
    "an unknown shape goes on after a pause")
assert(run({ { "down", 50, 50 }, { "to", 200, 200 }, { "rest", 600 }, { "to", 50, 200 }, { "rest", 600 }, { "up" } }, true)
    == "pause pause over", "two characters in one touch")
assert(run{ { "down", 50, 50 }, { "rest", 500 }, { "to", 110, 50 }, { "rest", 500 }, { "up" } } == "stick nudge stickEnd over")
assert(log[2][1] > 100 and math.abs(log[2][2]) < 1e-9, "pushed to the right")
assert(run({ { "down", 50, 50 }, { "to", 200, 200 }, { "rest", 1500 }, { "up" } }, true) == "pause stick stickEnd over",
    "the stick, reached without lifting")
run{ { "down", 150, 350 }, { "up" } }
assert(log[1] == "slot:2" and log[2] == "fire:2" and #log == 4)
run{ { "down", 50, 350 }, { "rest", 1100 }, { "up" } }
assert(log[2] == "fire:1" and log[3] == "fire:1+" and log[4] == "fire:1+", "staying runs it again: " .. table.concat(log, " "))
run{ { "down", 50, 50 }, { "to", 150, 360 }, { "rest", 480 }, { "to", 250, 360 }, { "up" } }
assert(log[1] == "slot:2" and log[2] == "slot:3" and log[3] == "fire:3", "drawn out to the ring, then along it: " .. table.concat(log, " "))
run{ { "down", 50, 350 }, { "to", 150, 150 }, { "to", 50, 50 }, { "up" } }
assert(log[#log - 1] == "stroke", "from the ring into the area: a character")
assert(not m:down(0, 500, 250), "outside belongs to what is there")
log = {}
m:down(0, 50, 50) m:move(10, 90, 90) m:cancel() m:up(20, 90, 90)
assert(table.concat(log, " ") == "over", "a cancelled touch does nothing")
-- the stick: still in the middle, faster farther out, with a limit
local v0, v1, v2, v3 = T.push(cfg, 5, 5), T.push(cfg, 20, 0), T.push(cfg, 60, 0), T.push(cfg, 900, 0)
assert(v0 == 0 and v1 > 0 and v2 > 3 * v1 and math.abs(v3 - 1600) < 1e-6)

---- characters: speed and size don't matter, the nearest comes first
local function stroke(f, n, k, dx) local p = {} for i = 0, n do local x, y = f((i / n) ^ k) p[#p + 1] = { dx + x * 100, y * 100 } end return p end
local function vee(t) return t, t < 0.5 and 2 * t or 2 - 2 * t end
local function bow(t) return math.cos(math.pi * t), -math.sin(math.pi * t) end
local A = MC.Alphabet.new(nil, {})
assert(A:enroll({ stroke(vee, 40, 1, 0), stroke(vee, 30, 1, 9), stroke(vee, 50, 1, 5) }, "do:back"))
assert(A:enroll({ stroke(bow, 40, 1, 0), stroke(bow, 30, 1, 9), stroke(bow, 50, 1, 5) }, "u"))
local slow = MC.normalize(stroke(vee, 200, 2, 300))
assert(A:recognize(slow).meaning[1] == "do:back", "drawn at another speed")
local r = A:rank(slow, 5)
assert(#r == 2 and r[1].record.meaning[1] == "do:back" and r[1].likely > 0.8 and math.abs(r[1].likely + r[2].likely - 1) < 1e-9)
-- colours: the shape as 32 coloured cells, and back
local cells = MC.toColors(slow)
assert(#cells == 32 and MC.same(MC.fromColors(cells), slow), "nothing is lost")
---- the stick's speed: the same way for any frame rate, no jump in speed, and it comes to rest
local function ride(step)
    local x, v, most, before = 0, 0, 0, 0
    for i = 1, 480 / step do
        local d
        d, v = T.follow(v, i * step <= 240 and 1000 or 0, step / 1000)
        x, most, before = x + d, math.max(most, math.abs(v - before)), v
    end
    return x, v, most
end
local x4, v4, most = ride(4)
local x40, v40 = ride(40)
assert(math.abs(x4 - x40) < 1e-6 and math.abs(v4 - v40) < 1e-6 and math.abs(x4 - 240) < 2 and v4 < 20 and most < 70)
---- the cases of functions/thumbInput.function; "write" as argument writes the answers
local function case(line)
    local out, k = {}, false
    local t = T.new(cfg, function(what, a, c)
        if what == "nudge" then return end
        local n = (what == "slot" or what == "fire") and a and " " .. a or ""
        out[#out + 1] = what .. n .. (what == "fire" and c and " again" or "")
        if what == "pause" then return k end
    end, where)
    for step in line:gmatch("[^;]+") do
        local name, x, y, ms = step:match("(%a+) (%d+) (%d+) (%d+)")
        if name then t[name](t, tonumber(ms), tonumber(x), tonumber(y)) else k = step:match("%a+") == "known" end
    end
    return #out > 0 and table.concat(out, "; ") or "nothing"
end
local base, answers = "functions/thumbInput.function/thumbInput.", {}
for line in io.lines(base .. "input") do answers[#answers + 1] = case(line) end
if arg[1] == "write" then
    local f = assert(io.open(base .. "output", "w"))
    f:write(table.concat(answers, "\n"), "\n")
    f:close()
end
local i = 0
for line in io.lines(base .. "output") do i = i + 1 assert(line == answers[i], "case " .. i .. ": " .. tostring(answers[i])) end
assert(i == #answers)
print("thumb input ok")
