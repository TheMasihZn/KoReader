-- The endless table (apps/kos/ui/wallmap.lua): luajit tools/corridor/wallmap_test.lua, from the repository root
package.path = "frontend/?.lua;" .. package.path
local M = require("apps/kos/ui/wallmap")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL", what) end end
local function near(a, b, e) return math.abs(a - b) <= (e or 1e-6) end
local L = M.lens(600, 412, 0.42, 4) -- the same numbers as functions/endlessWall.function
ok(near(L.x(100), 95.144, 1e-3) and near(L.slope(100), 0.783, 1e-3) and near(L.x(-600), -206) and near(L.x(300), 161.399, 1e-3), "values")
math.randomseed(1)
for _i, d in ipairs{ { 720, 1500, 80, { { id = 1, col = 0, t = 300, w = 560, h = 1040 }, { id = 2, col = 0, t = 400, w = 300, h = 400 }, { id = 3, col = 4, t = 900, w = 560, h = 1040 }, { id = 4, col = 4, t = 1700, w = 400, h = 300 } } },
    { 1812, 1700, 90, { { id = 1, col = 9, t = 0, w = 1200, h = 1200 } } }, { 300, 300, 60, {} } } do
    local W, H, q = d[1], d[2], d[3]
    local w = M.wall{ count = 73, cw = 2 * q, ch = 3 * q, W = W, H = H, sheets = d[4] }
    for i = 1, 73 do local s, t = w:place(i) ok(w:at(s, t).i == i, "a free place for each icon " .. i) end
    for _j, p in ipairs(w.sheets) do ok(w:at(p.s, p.t).sheet == p, "a sheet is at its middle")
        for _k, o in ipairs(w.sheets) do ok(o == p or math.abs(M.wrap(o.s - p.s, w.S)) >= (o.w + p.w) / 2 - 1 or math.abs(M.wrap(o.t - p.t, w.T)) >= (o.h + p.h) / 2 - 1, "sheets do not lie on each other") end end
    local bend = M.bend({ { cx = 0.3 * W, cy = 0.5 * H, r = 0.08 * W }, { x = 0.6 * W, y = 0.2 * H, w = 0.25 * W, h = 0.2 * H } }, W, H)
    for _j, at in ipairs{ { 0, 0 }, { w.sheets[1] and w.sheets[1].s or 50, w.sheets[1] and w.sheets[1].t or 70 }, { w.S / 2, w.T / 2 } } do
        local v, b, worst, bent = M.view(w, at[1], at[2], W, H), M.view(w, at[1], at[2], W, H, bend), 0, 0
        for _ = 1, 1500 do
            local x, y = math.random() * W, math.random() * H
            local X, Y = v.to(v.from(x, y))
            worst = math.max(worst, math.abs(X - x), math.abs(Y - y))
            if math.sqrt((x - 0.3 * W) ^ 2 + (y - 0.5 * H) ^ 2) > 0.08 * W + 8 and not (x > 0.6 * W - 8 and x < 0.85 * W + 8 and y > 0.2 * H - 8 and y < 0.4 * H + 8) then
                X, Y = b.to(b.from(x, y))
                bent = math.max(bent, math.abs(X - x), math.abs(Y - y))
            end
        end
        ok(worst < 1e-5, "the way back " .. worst)
        ok(bent < 1.5, "the way back around pins " .. bent)
        ok(near(v.X.s(W / 2 - 1e-9) - v.X.s(-W / 2 + 1e-9), w.S, 1e-3) and near(v.X.x(w.S / 2 * 0.3 + w.S), v.X.x(w.S / 2 * 0.3) + W), "the whole round is seen")
        ok(v.scale(0, 0, 2 * q) > 0.6 and v.scale(w.S / 2, 0, 2 * q) < 1, "icons get smaller towards the edge")
    end
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
