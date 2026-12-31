-- The endless table (apps/kos/ui/wallmap.lua): luajit tools/corridor/wallmap_test.lua, from the repository root
package.path = "frontend/?.lua;" .. package.path
local M = require("apps/kos/ui/wallmap")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL", what) end end
local function near(a, b, e) return math.abs(a - b) <= (e or 1e-6) end
local L = M.lens(600, 412, 0.42, 4) -- the same numbers as functions/endlessWall.function
ok(near(L.x(100), 95.144, 1e-3) and near(L.slope(100), 0.783, 1e-3) and near(L.x(-600), -206) and near(L.x(300), 161.399, 1e-3), "values")
math.randomseed(1)
for _i, d in ipairs{ { 720, 1500, 80, { { id = 1, c = 0, r = 1, w = 560, h = 1040 }, { id = 2, c = 0, r = 2, w = 300, h = 400 }, { id = 3, c = 4, r = 4, w = 560, h = 1040 }, { id = 4, c = 4, r = 7, w = 400, h = 300 } } },
    { 1812, 1700, 90, { { id = 1, c = 9, r = 0, w = 1200, h = 1200 } } }, { 300, 300, 60, {} } } do
    local W, H, q = d[1], d[2], d[3]
    local w = M.wall{ count = 73, cw = 2 * q, ch = 3 * q, W = W, H = H, sheets = d[4] }
    for i = 1, 73 do local s, t = w:place(i) ok(w:at(s, t).i == i, "a free place for each icon " .. i) end
    do -- the icons go on around the sheets: no hole before the last one, and the same places as before when none is open
        local last, holes = w.cell[73], 0
        local function order(k) return math.floor(k / w.rows) * w.rows + w.rows - 1 - k % w.rows end
        for k = 0, w.cols * w.rows - 1 do
            local s, t = (math.floor(k / w.rows) + 0.5) * w.cw, (k % w.rows + 0.5) * w.ch
            if order(k) < order(last) and not w.icon[k] and not w:at(s, t).sheet then
                local covered = false -- a cell that a sheet covers only in part
                for _j, p in ipairs(w.sheets) do if (math.floor(k / w.rows) - p.c) % w.cols < math.ceil(p.w / w.cw) and (k % w.rows - p.r) % w.rows < math.ceil(p.h / w.ch) then covered = true end end
                if not covered then holes = holes + 1 end
            end
        end
        ok(holes == 0, "no hole between the icons " .. holes)
        local shut = M.wall{ count = 73, cw = 2 * q, ch = 3 * q, W = W, H = H, sheets = {}, rows = w.rows }
        local one = M.wall{ count = 73, cw = 2 * q, ch = 3 * q, W = W, H = H, rows = w.rows, hide = { [20] = true }, sheets = { { id = 9, c = math.floor(shut.cell[20] / w.rows), r = 2, w = 4 * q, h = 6 * q } } }
        local stay = 0
        for i = 1, 73 do if one.cell[i] == shut.cell[i] then stay = stay + 1 end end
        ok(stay > 0 and stay < 72 and not one:place(20), "some stay, some make room, the open one has no icon")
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
        ok(v.scale(0, 0, 2 * q) > 0.6 and v.scale(w.S / 2, 0, 2 * q) < 1, "icons get smaller towards the edge")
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
