-- luajit tools/corridor/manifold_test.lua   (from the repository's folder)
package.path = "frontend/?.lua;" .. package.path
local M = require("apps/kos/ui/manifold")
local Lens = require("apps/kos/lens")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL " .. what) end end
local function near(a, b, e) return a and b and math.abs(a - b) < (e or 1e-6) end
math.randomseed(3)
local q, R = 40, 400

ok(M.at(nil, 5, 5).bits == 0, "flat: no entropy")
for _, m in ipairs{ 0.25, 0.5, 0.75, 1 } do
    local s = M.source(400, 400, R, m, math.pi)
    for _ = 1, 300 do
        local x, y = 400 + (math.random() - 0.5) * 700, 400 + (math.random() - 0.5) * 700
        local u, v = s:toSource(x, y)
        local bx, by = s:toScreen(u, v)
        ok(near(bx, x, 1e-5) and near(by, y, 1e-5), "there and back, m " .. m)
        local r = math.sqrt((x - 400) ^ 2 + (y - 400) ^ 2)
        if r > 20 and not (math.abs(y - 400) < 1 and x < 400) then
            local a = M.at(s, x, y)
            ok(near(a.N, (R / r) ^ (1 - m), 1e-4), "density is the one written down, m " .. m)
            ok(a.leak < 1e-8, "lines cross at right angles, m " .. m)
            -- no curvature away from the source: the mean of ln N on a small circle is ln N in its middle
            local mean = 0
            for i = 0, 15 do mean = mean + math.log((R / math.sqrt((x - 400 + 9 * math.cos(i * math.pi / 8)) ^ 2 + (y - 400 + 9 * math.sin(i * math.pi / 8)) ^ 2)) ^ (1 - m)) / 16 end
            ok(near(mean, math.log(a.N), 1e-4), "no curvature, m " .. m)
        end
    end
end
-- the lattice closes across the cut only for whole right angles
local function closes(m)
    local s, worst = M.source(400, 400, R, m, math.pi), 0
    for _, r in ipairs{ 90, 170, 333 } do
        local u, v = s:toSource(400 - r, 400 + 1e-9)
        local u2, v2 = s:toSource(400 - r, 400 - 1e-9)
        local function off(a, b) -- the same place of the unit cell, up to quarter turns
            a, b = (a - 400) / q, (b - 400) / q
            return a, b
        end
        local a, b = off(u, v)
        local c, d = off(u2, v2)
        local best = math.huge
        for _ = 1, 4 do
            a, b = -b, a
            best = math.min(best, math.abs(a - c) + math.abs(b - d))
        end
        worst = math.max(worst, best)
    end
    return worst < 1e-6
end
ok(closes(0.75) and closes(0.5) and closes(0.25) and closes(1), "closes for quarters")
ok(not closes(0.6) and not closes(0.9), "does not close for others")

-- the maps UniOS already has: nothing is lost, straight rows do not leak, the bent lens does
local screen, key = { x = 0, y = 0, w = 720, h = 1000 }, { x = 220, y = 500, w = 280, h = 200 }
local rows, hole = Lens.beside(key, screen), Lens.hole(key, Lens.reachRect(key, screen, 0.6))
local function measure(map)
    local sum, area, leak, worst, k = 0, 0, 0, 0, 0
    local b = map.bounds
    for x = b.x + 1, b.x + b.w - 1, 2 do for y = b.y + 1, b.y + b.h - 1, 2 do
        local a = map:contains(x, y) and M.at(map, x + 0.25, y + 0.25)
        if a then
            sum, area, leak, k = sum + a.N * a.N * 4, area + 4, leak + a.leak, k + 1
            worst = math.max(worst, a.leak)
        end
    end end
    return sum / (map.source.w * map.source.h), leak / k, worst, area
end
local r_all, r_leak, r_worst = measure(rows)
local h_all, h_leak, h_worst = measure(hole)
ok(near(r_all, 1, 0.02), "rows: every quantum is still there: " .. r_all)
ok(near(h_all, 1, 0.03), "hole: every quantum is still there: " .. h_all)
ok(r_worst < 1e-9, "rows: no leak")
ok(h_worst > 0.01, "hole: leaks")
print(string.format("straight: quanta %.3f, bits %.3f, leak %.4f   bent: quanta %.3f, leak mean %.4f, worst %.4f",
    r_all, M.at(rows, 100, 600).bits, r_leak, h_all, h_leak, h_worst))

local ring = M.dashes(M.circle(0, 0, 80), 0, 2 * math.pi * 80, 4)
local last, first = ring[#ring], ring[1]
ok(near(#ring, math.floor(2 * math.pi * 20 + 0.5)), "ring: whole number of dashes")
ok(near(math.sqrt((last[3] - first[1]) ^ 2 + (last[4] - first[2]) ^ 2), 2, 0.05), "ring closes")
local d = M.dashes(M.line(rows, "v", 600), 0, 720, 8)
ok(near(d[1][3] - d[1][1], 4 * 440 / 720, 1e-6), "dashes shorten with the density")
local s = M.shared({ { 40, 80 }, { 40, 120 }, { 80, 200 }, { 50, 80 } }, q)
ok(#s.u == 1 and s.u[1] == 1 and #s.v == 1 and s.v[1] == 2, "only lines that two places stand on")
print(n - bad .. "/" .. n .. " ok") os.exit(bad == 0 and 0 or 1)
