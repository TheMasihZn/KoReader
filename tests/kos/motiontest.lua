-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The formulas of apps/kos/ui/motion.lua: smooth, bounded, and the same whatever the frame rate is.
package.path = "frontend/?.lua;" .. package.path
local Motion = require("apps/kos/ui/motion")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end

-- place and speed have no jumps: the second difference stays small everywhere, also at the start and the end
local function smooth(name, f, from, to, peak)
    local h, worst = 1e-4, 0
    local last
    for t = from - 0.01, to + 0.01, h do
        local v = (f(t + h) - f(t)) / h
        if last then worst = math.max(worst, math.abs(v - last)) end
        last = v
    end
    check(worst < peak, name .. ": the speed changes by at most " .. worst .. " in a tenth of a millisecond")
end
smooth("ease", Motion.ease, 0, 0.3, 0.2)
smooth("bump", function(t) return Motion.bump(t, Motion.PULSE) end, 0, Motion.PULSE, 0.2)
smooth("cross", function(t) return Motion.cross(t, Motion.SWAP) end, 0, Motion.SWAP, 0.2)
smooth("rubber", function(x) return Motion.rubber(x * 100, 50) / 100 end, -3, 3, 0.2)

check(Motion.ease(0) == 0 and Motion.ease(-1) == 0, "opening starts at the thing that was touched")
check(1 - Motion.ease(Motion.LONGEST) < 0.002, "and is there in time")
for t = 0, 1, 0.01 do check(Motion.ease(t + 0.01) >= Motion.ease(t) and Motion.ease(t) <= 1, "never back, never too far") end
check(math.abs(Motion.push(1 / Motion.NUDGE_SPEED) - 1) < 1e-9, "the push is strongest at 1 / w")
for t = 0, 1, 0.003 do check(Motion.push(t) >= 0 and Motion.push(t) <= 1, "the push stays between 0 and 1") end
check(Motion.LONGEST <= 0.4 and Motion.PULSE <= 0.4 and Motion.SWAP <= 0.4, "nothing takes longer than Doherty's 400 ms")

for x = -4000, 4000, 7 do
    local y = Motion.rubber(x, 90)
    check(math.abs(y) < 90 and y * x >= 0 and math.abs(y) <= math.abs(x), "rubber " .. x)
    check(math.abs(Motion.rubber(x + 1, 90)) >= math.abs(y) or x < 0, "further is never less")
end
check(Motion.rubber(5, 0) == 0, "no room, no rubber")
check(Motion.stretch(5, 0, 10, 50) == 5, "inside nothing is changed")
check(Motion.stretch(12, 0, 10, 50) > 10 and Motion.stretch(12, 0, 10, 50) < 12, "past the end it follows slower")
check(Motion.stretch(-3, 0, 10, 50) < 0 and Motion.stretch(-3, 0, 10, 50) > -3, "and before the start")

local a, b = { x = 10, y = 20, w = 30, h = 40 }, { x = 0, y = 0, w = 500, h = 800 }
for _, k in ipairs{ "x", "y", "w", "h" } do
    check(Motion.between(a, b, 0)[k] == a[k] and Motion.between(a, b, 1)[k] == b[k], "from one to the other: " .. k)
end
-- what opens keeps its shape, can be read from the first picture on, and starts on the screen
for _, from in ipairs{ { x = 10, y = 20, w = 30, h = 40 }, { x = 690, y = 1650, w = 30, h = 40 }, { x = 0, y = 0, w = 720, h = 90 } } do
    for _, to in ipairs{ { x = 60, y = 500, w = 600, h = 300 }, { x = 0, y = 0, w = 720, h = 1700 }, { x = 200, y = 100, w = 120, h = 900 } } do
        local s = Motion.start(from, to, 720, 1700)
        for p = 0, 1, 0.1 do
            local r = Motion.between(s, to, p)
            check(math.abs(r.w / r.h - to.w / to.h) < 1e-9, "the shape stays")
            check(r.w >= 0.6 * to.w - 1e-9 and r.w <= to.w + 1e-9, "big enough to read")
            check(r.x >= -1e-9 and r.y >= -1e-9 and r.x + r.w <= 720 + 1e-6 and r.y + r.h <= 1700 + 1e-6, "on the screen")
        end
    end
end
for i = 0, 11 do check(Motion.inset(12, i) >= Motion.inset(12, i + 1), "corner row " .. i) end
check(Motion.inset(12, 12) == 0, "below the corner the edge is straight")

-- blur: keeps the brightness, keeps an even picture, and changes smoothly with its reach
local w, h = 24, 18
local function image(fn)
    local p = {}
    for y = 0, h - 1 do for x = 0, w - 1 do for c = 0, 3 do p[(y * w + x) * 4 + c] = fn(x, y, c) end end end
    return p
end
local even, out, mid = image(function() return 77 end), {}, {}
for _, r in ipairs{ 0, 0.3, 1, 2.6, 5 } do
    Motion.blur(even, out, w, h, r, mid)
    local same = true
    for i = 0, w * h * 4 - 1 do same = same and out[i] == 77 end
    check(same, "an even picture stays even, reach " .. r)
end
local dot = image(function(x, y) return x == 12 and y == 9 and 250 or 0 end)
Motion.blur(dot, out, w, h, 0, mid)
local same = true
for i = 0, w * h * 4 - 1 do same = same and out[i] == dot[i] end
check(same, "no reach, no blur")
local last = 251
for r = 0, 3, 0.1 do
    Motion.blur(dot, out, w, h, r, mid)
    local v = out[(9 * w + 12) * 4]
    check(v <= last and (last > 250 or last - v < 80), "softer step by step at " .. r .. ": " .. v)
    last = v
end
print(("motion: %d checks, %d failed"):format(n, failed))
os.exit(failed == 0 and 0 or 1)
