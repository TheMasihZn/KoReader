-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The endless table (apps/kos/ui/wallmap.lua): luajit tools/corridor/wallmap_test.lua, from the repository root
package.path = "frontend/?.lua;" .. package.path
local M = require("apps/kos/ui/wallmap")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL", what) end end
local function near(a, b, e) return math.abs(a - b) <= (e or 1e-6) end
local L = M.lens(600, 412, 16) -- the same numbers as functions/endlessWall.function
ok(L.x(100) == 100 and L.slope(190) == 1 and near(L.x(198), 196.928, 1e-3) and near(L.slope(198), 0.510, 1e-3) and near(L.x(-600), -206) and near(L.slope(300), 16 / 804), "values")
for i = 1, 5 do ok(near((L.x(185 + 6 * i + 1e-4) - L.x(185 + 6 * i - 1e-4)) / 2e-4, L.slope(185 + 6 * i), 1e-5), "the slope is that of the map " .. i) end
do -- zooming: the band first, then the lens; one goes over into the other without a jump
    local b0, r0 = M.zoom(1, 644, 1500, 25)
    local b1, r1 = M.zoom(1.05, 644, 1500, 25)
    local b2, r2 = M.zoom(2, 644, 1500, 25)
    local b3, r3 = M.zoom(0.5, 644, 1500, 25)
    ok(b0 == 25 and r0 == 1 and b1 < 25 and b1 > 2 and r1 == 1 and near(b2, 2) and r2 > 1.8 and r2 < 2 and b3 == 25 and r3 == 0.5, "zoom " .. b1 .. " " .. b2 .. " " .. r2)
end
math.randomseed(1)
for _i, d in ipairs{ { 720, 1500, 80, { { id = 1, c = 0, r = 1, w = 560, h = 1040 }, { id = 2, c = 0, r = 2, w = 300, h = 400 }, { id = 3, c = 4, r = 4, w = 560, h = 1040 }, { id = 4, c = 4, r = 7, w = 400, h = 300 } } },
    { 1812, 1700, 90, { { id = 1, c = 9, r = 0, w = 1200, h = 1200 } } }, { 300, 300, 60, {} } } do
    local W, H, q = d[1], d[2], d[3]
    local w = M.wall{ count = 73, cw = 2 * q, ch = 3 * q, W = W, H = H, sheets = d[4] }
    for i = 1, 73 do local s, t = w:place(i) ok(w:at(s, t).i == i, "a free place for each icon " .. i) end
    do -- one thing in a cell; only the rows that are covered move, each side in its order (functions/fermionTable.function)
        local shut = M.wall{ count = 73, cw = 2 * q, ch = 3 * q, W = W, H = H, sheets = {}, rows = w.rows }
        local c0, r0 = math.floor(shut.cell[20] / w.rows), shut.cell[20] % w.rows
        local one = M.wall{ count = 73, cw = 2 * q, ch = 3 * q, W = W, H = H, rows = w.rows, hide = { [20] = true }, sheets = { { id = 9, c = c0 - 1, r = r0, w = 6 * q, h = 3 * q } } }
        local other, order, far = 0, 0, 0
        for i = 1, 73 do if i ~= 20 then
            local c, r, C, R = math.floor(shut.cell[i] / w.rows), shut.cell[i] % w.rows, math.floor(one.cell[i] / w.rows), one.cell[i] % w.rows
            if r ~= R or r ~= r0 and c ~= C then other = other + 1 end
            if r == r0 then
                local a, b = M.wrap(c - c0, one.cols), M.wrap(C - c0, one.cols)
                if a * b < 0 and math.abs(a) < one.cols / 2 - 2 or math.abs(b) < 2 then order = order + 1 end
                far = math.max(far, math.abs(M.wrap(b - a, one.cols)))
            end
        end end
        ok(other == 0 and order == 0 and far == 1 and not one:place(20), "three wide: its row moves one cell to each side, nothing else moves " .. other .. " " .. order .. " " .. far)
        local again = M.wall{ count = 73, cw = 2 * q, ch = 3 * q, W = W, H = H, sheets = {}, rows = one.rows }
        for i = 1, 73 do ok(again.cell[i] == shut.cell[i], "closed: every icon is back") end
    end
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
        local small = 0
        for x = 0, W - 1 do for y = 0, H - 1, 7 do if v.X.slope(v.X.s(x + 0.5 - W / 2)) < 0.95 or v.Y.slope(v.Y.s(y + 0.5 - H / 2)) < 0.95 then small = small + 1 end end end
        small = small / W / math.ceil(H / 7)
        if _j == 1 then print(("%d x %d: smaller than 95 %% on %.1f %% of the page"):format(W, H, 100 * small)) end
        ok(small < (W > 300 and 0.15 or 0.3), "the band is narrow " .. small)
        ok(v.scale(0, 0, 2 * q) == 1 and v.scale(w.S / 2, 0, 2 * q) < 1, "icons get smaller towards the edge")
    end
end
do
    local O = { { x = 40, y = 40, w = 30, h = 30 }, { x = 70, y = 40, w = 20, h = 60 } }
    local x, y = M.free({ x = 10, y = 10, w = 20, h = 20 }, O, 100, 100)
    ok(x == 10 and y == 10, "a free place stays")
    x, y = M.free({ x = 45, y = 25, w = 20, h = 20 }, O, 100, 100)
    ok(x == 45 and y == 20, "just above what is in the way")
    ok(M.free({ x = 0, y = 0, w = 90, h = 90 }, O, 100, 100) == nil, "no room")
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
