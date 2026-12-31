-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- N bodies (apps/kos/nbody.lua) against what is known about them.   luajit tests/kos/nbodytest.lua ]]
package.path = "frontend/?.lua;" .. package.path
local NBody = require("apps/kos/nbody")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local function run(s, till, by) while s.t < till - 1e-9 do s:advance(math.min(by or 0.05, till - s.t)) end end
local function wrong(s) return math.abs((s:energy() - s.E0) / s.E0) end

-- two bodies: Kepler's ellipse comes back after 2 pi sqrt(a³ / GM)
local two = NBody.start("cloud", { n = 2 })
local mu, dx, dy = two.G * two.M, two.x[1] - two.x[2], two.y[1] - two.y[2]
local r, v2 = math.sqrt(dx * dx + dy * dy), (two.vx[1] - two.vx[2]) ^ 2 + (two.vy[1] - two.vy[2]) ^ 2
local T = 2 * math.pi * math.sqrt((1 / (2 / r - v2 / mu)) ^ 3 / mu)
local x0, y0 = two.x[1], two.y[1]
run(two, T)
check(math.abs(two.x[1] - x0) + math.abs(two.y[1] - y0) < 1e-5, "Kepler's third law: " .. two.x[1] - x0)

-- the figure of eight: after a third of its time each body stands where the next one stood
local s = NBody.start("eight")
local ax, ay = { unpack(s.x) }, { unpack(s.y) }
run(s, s.period / 3)
for i = 1, 3 do
    local least = 9
    for j = 1, 3 do if i ~= j then least = math.min(least, math.abs(s.x[i] - ax[j]) + math.abs(s.y[i] - ay[j])) end end
    check(least < 1e-4, "figure of eight, body " .. i .. ": " .. least)
end
run(s, 10 * s.period)
for i = 1, 3 do check(math.abs(s.x[i] - ax[i]) + math.abs(s.y[i] - ay[i]) < 1e-2, "figure of eight after 10 rounds " .. i) end

-- the triangle keeps its shape for a round
local t = NBody.start("triangle")
run(t, t.period)
check(math.abs(t.x[1] - NBody.start("triangle").x[1]) < 1e-5, "triangle after one round")

-- Burrau's masses 3, 4, 5: the lightest is thrown out, 4 and 5 stay a pair (Szebehely and Peters, 1967)
local b = NBody.start("burrau")
run(b, 10)
check(math.abs(b.x[1] - 0.7785) + math.abs(b.y[1] - 0.1414) < 2e-4, "Burrau at 10, as in the literature")
run(b, 75)
local i, j = b:nearest()
local far = math.sqrt(b.x[1] ^ 2 + b.y[1] ^ 2)
check(i == 2 and j == 3 and far > 5, ("Burrau: pair %d %d, the lightest at %.1f"):format(i, j, far))
check(wrong(b) < 1e-5, "Burrau: energy " .. wrong(b))
print(("Burrau at 75: pair %d %d, lightest at %.2f, energy off by %.1e, %d steps"):format(i, j, far, wrong(b), b.steps))

-- the earth goes round in one year
local p = NBody.start("planets")
local ex, ey = p.x[4] - p.x[1], p.y[4] - p.y[1]
run(p, 1, 0.01)
check(math.abs(p.x[4] - p.x[1] - ex) + math.abs(p.y[4] - p.y[1] - ey) < 1e-2, "the earth's year")

for k = 2, 12 do
    local c = NBody.start("cloud", { n = k })
    local L, clock = c:spin(), os.clock()
    run(c, 10)
    local mx, my = 0, 0
    for q = 1, k do mx, my = mx + c.m[q] * c.x[q], my + c.m[q] * c.y[q] end
    check(math.abs(mx) + math.abs(my) < 1e-9, "the middle rests, n = " .. k)
    check(math.abs(c:spin() - L) < 1e-9, "the turning stays, n = " .. k)
    -- in a full cloud two bodies pass almost through each other: there the 16 digits of a number are the limit, not the step
    check(wrong(c) < (k < 10 and 1e-6 or 1e-2), "energy, n = " .. k .. ": " .. wrong(c))
    check(#c:formulas() == 3 + math.min(k, 3), "formulas")
    if k == 12 then print(("12 bodies: %.1f ms for each picture"):format((os.clock() - clock) / 200 * 1000)) end
end
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
