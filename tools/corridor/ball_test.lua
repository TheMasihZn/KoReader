-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The ball of controls (apps/kos/ui/ball.lua): luajit tools/corridor/ball_test.lua
package.path = "frontend/?.lua;" .. package.path
local B = require("apps/kos/ui/ball")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL", what) end end
local P = B.points(24)
local least = 9
for i = 1, 24 do ok(math.abs(P[i][1] ^ 2 + P[i][2] ^ 2 + P[i][3] ^ 2 - 1) < 1e-9, "on the sphere")
    for j = 1, i - 1 do least = math.min(least, math.sqrt((P[i][1] - P[j][1]) ^ 2 + (P[i][2] - P[j][2]) ^ 2 + (P[i][3] - P[j][3]) ^ 2)) end end
print("24 places, the nearest two are apart by", least, "radii")
ok(least > 0.55, "none too near to another")
math.randomseed(2)
local M = B.UNIT
for _ = 1, 300 do
    local a, b = B.lift(-math.random() * 0.7, -math.random() * 0.7), B.lift(-math.random() * 0.7, -math.random() * 0.7)
    local N = B.turn(M, a, b)
    local back = { M[1] * a[1] + M[4] * a[2] + M[7] * a[3], M[2] * a[1] + M[5] * a[2] + M[8] * a[3], M[3] * a[1] + M[6] * a[2] + M[9] * a[3] } -- what lies at a
    local there = B.apply(N, back)
    ok(math.abs(there[1] - b[1]) + math.abs(there[2] - b[2]) + math.abs(there[3] - b[3]) < 1e-6, "what is under the finger stays under it")
    M = N
end
local d = M[1] * (M[5] * M[9] - M[6] * M[8]) - M[2] * (M[4] * M[9] - M[6] * M[7]) + M[3] * (M[4] * M[8] - M[5] * M[7])
ok(math.abs(d - 1) < 1e-9, "still a rotation")
ok(B.lift(0.8, 0.8) == nil and B.lift(0, 0)[3] == 1, "beside it")
local seen = {}
for _i, i in ipairs(B.order(P, -0.5, -0.5)) do ok(not seen[i], "each once") seen[i] = true end
-- every place can be brought under the thumb with few turns inside the quarter
local spots, most = {}, 0
for _i, x in ipairs{ -0.1, -0.5, -0.9 } do for _j, y in ipairs{ -0.1, -0.5, -0.9 } do spots[#spots + 1] = B.lift(x, y) end end
local thumb = B.lift(-0.5, -0.5)
local function far(p) return math.acos(math.min(1, p[1] * thumb[1] + p[2] * thumb[2] + p[3] * thumb[3])) end
for i = 1, 24 do
    local N, turns = B.UNIT, 0
    while far(B.apply(N, P[i])) > 0.5 and turns < 9 do
        local best
        for _a, a in ipairs(spots) do for _b, b in ipairs(spots) do
            local T = B.turn(N, a, b)
            if not best or far(B.apply(T, P[i])) < far(B.apply(best, P[i])) then best = T end
        end end
        N, turns = best, turns + 1
    end
    most = math.max(most, turns)
    ok(turns <= 3, "place " .. i .. " comes under the thumb: " .. turns)
end
print("most turns for one of 24:", most)
-- space and time in one unit: no other radius has fewer steps
local share, sum = {}, 0
for k = 1, 27 do share[k] = 1 / k sum = sum + 1 / k end
for k = 1, 27 do share[k] = share[k] / sum end
for _i, s in ipairs{ { 720, 1500, 160 }, { 1812, 1800, 160 }, { 1400, 800, 100 } } do
    local R, places, J = B.best(share, s[3], s[1], s[2], 0.8)
    print(("%d x %d: radius %.2f quanta, %d places, %.3f steps more than a tap"):format(s[1], s[2], 2 * R / s[3], places, J))
    ok(places >= 27 and J < 1, "best")
    local R2, _p, J2 = B.best(share, s[3], s[1], s[2], 0.95)
    ok(R2 <= R, "who works on the table gets a smaller ball " .. R2)
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
