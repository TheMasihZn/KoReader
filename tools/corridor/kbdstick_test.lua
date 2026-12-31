-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- tools/corridor/kbdstick_test.lua: the keyboard's red pointing stick (apps/kos/kbdstick.lua)
package.path = "frontend/?.lua;" .. package.path
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1 print("FAIL " .. what) end
end
G_reader_settings = { readSetting = function() return nil end }
package.loaded["device"] = { screen = { getWidth = function() return 1000 end, getHeight = function() return 2000 end } }
local S = require("apps/kos/kbdstick")

check(S.side() == "right" and S.enabled(), "default: on, right side")
check(S.width(160) == math.floor(7 / 25.4 * 160 + 0.5), "7 mm wide")
local r = S.rect({ x = 600, y = 1500, w = 400, h = 500 }, "right", 100, 40)
check(r.x == 960 and r.w == 40 and r.h == 200 and r.y == 1650, "right: at the outer edge, two keys tall, centred")
r = S.rect({ x = 0, y = 1500, w = 400, h = 150 }, "left", 100, 40)
check(r.x == 0 and r.h == 150, "left: outer edge; never taller than the half")

local vx, vy = S.speed(2, 0, 160) -- 0.3 mm: resting finger
check(vx == 0 and vy == 0, "dead zone")
local a = S.speed(20, 0, 160) -- 3.2 mm
local b = S.speed(40, 0, 160) -- 6.4 mm
check(a > 0 and b > 2 * a, "further push: more than proportionally faster")
local big = S.speed(5000, 0, 160)
check(math.abs(big - S.MAX_MM_S / 25.4 * 160) < 1e-6, "capped")
vx, vy = S.speed(0, -40, 160)
check(vx == 0 and vy < 0, "direction kept")

-- the push loop with a fake clock and pointer
local t, queued = 0, nil
local moved = { x = 0, y = 0 }
local P = { pos = { x = 500, y = 500, visible = true } }
function P.get() return P.pos end
function P.moveTo(x, y) P.pos = { x = x, y = y, visible = true } end
function P.nudge(dx, dy) moved.x, moved.y = moved.x + dx, moved.y + dy end
local clicks = 0
function P.click() clicks = clicks + 1 return true end
local st = S:new{ dpi = 160, pointer = P, now = function() return t end,
    schedule = function(_, fn) queued = fn end, unschedule = function() queued = nil end }
st:push(40, 0)
for _ = 1, 60 do t = t + 0.016; if queued then local q = queued; queued = nil; q() end end
local expect = S.speed(40, 0, 160) * 0.96
check(math.abs(moved.x - expect) <= 2 and moved.y == 0, "about a second of push moves speed x 1 s")
st:release()
check(queued == nil, "release stops the loop")
local before = moved.x
t = t + 1
check(moved.x == before, "nothing after release")
check(st:tap() and clicks == 1, "tap clicks")
P.pos = nil
st:push(0, 0)
check(P.pos and P.pos.visible, "no pointer yet: one appears")
st:release()

print(string.format("kbdstick: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
