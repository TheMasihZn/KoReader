-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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

-- beside: no line breaks anywhere, in place and in slope, and nothing is lost
for _, c in ipairs{ { key }, { { x = 0, y = 500, w = 250, h = 300 }, { x = 470, y = 500, w = 250, h = 300 } }, { { x = 420, y = 0, w = 300, h = 250 } } } do
    local map = M.beside(c, screen)
    local worst, jump, kink, least = 0, 0, 0, math.huge
    for u = 0, 720, 20 do
        local x0, s0
        for v = 0, 1000, 0.5 do
            local x = map:toScreen(u, v)
            local back = map:toSource(x, v)
            worst = math.max(worst, math.abs(back - u))
            if x0 then
                jump = math.max(jump, math.abs(x - x0))
                if s0 then kink = math.max(kink, math.abs(x - x0 - s0) / 0.5) end
                s0 = x - x0
            end
            x0 = x
        end
    end
    for x = 1, 719 do for y = 5, 995, 30 do least = math.min(least, M.at(map, x, y).N) end end
    ok(worst < 1e-6, "beside: back " .. worst)
    ok(least > 0, "beside: one-to-one")
    local half = 0 -- the same with half the step: a break would keep its size, a smooth line halves
    for u = 0, 720, 20 do
        local x0
        for v = 0, 1000, 0.25 do
            local x = map:toScreen(u, v)
            if x0 then half = math.max(half, math.abs(x - x0)) end
            x0 = x
        end
    end
    ok(half < 0.55 * jump, "beside: no jump " .. jump .. " " .. half)
    local k = c[1]
    local y = k.y + k.h / 2
    local hidden = 0
    for _i, s in ipairs(c) do hidden = hidden + map:toSource(s.x + s.w, y) - map:toSource(s.x, y) end
    ok(near(map:toSource(0, y), 0, 1e-3) and near(map:toSource(720, y), 720, 1e-3), "beside: the edges stay")
    ok(near(map:toSource(300, k.y > 0 and 5 or 995), 300, 0.01), "beside: far away nothing moves")
    print(string.format("beside: step %.3f, half step %.3f, change of slope %.4f, density %.3f, hidden %.1f of 720", jump, half, kink, map.N, hidden))
end

-- gather and core: a way back, one-to-one, no jump in place, slope or second derivative, l'Hopital in the middle
local function smooth(name, map, W, H, mx, my, slope)
    local worst, least = 0, math.huge
    for x = 3, W - 3, 9 do for y = 3, H - 3, 9 do
        local u, v = map:toSource(x, y)
        local x2, y2 = map:toScreen(u, v)
        worst = math.max(worst, math.abs(x2 - x), math.abs(y2 - y))
        local h = 1e-3
        local a, c = map:toSource(x + h, y) local a1, c1 = map:toSource(x - h, y)
        local b, d = map:toSource(x, y + h) local b1, d1 = map:toSource(x, y - h)
        least = math.min(least, ((a - a1) * (d - d1) - (b - b1) * (c - c1)) / 4 / h / h)
    end end
    ok(worst < 1e-5, name .. ": back " .. worst)
    ok(least > 0, name .. ": one-to-one " .. least)
    -- along many lines of the screen: the largest change of the 1st, 2nd derivative over a step halves with the step
    local function change(h)
        local first, second = 0, 0
        for _, y in ipairs{ my, my + 37.3, my - 61.7, H * 0.3, H * 0.62 } do
            local p, d1, d2
            for x = 20, W - 20, h do
                local u, v = map:toSource(x, y)
                local w = u + 0.37 * v
                local e1 = p and (w - p) / h
                local e2 = e1 and d1 and (e1 - d1) / h
                if e1 and d1 then first = math.max(first, math.abs(e1 - d1)) end
                if e2 and d2 then second = math.max(second, math.abs(e2 - d2)) end
                p, d1, d2 = w, e1, e2
            end
        end
        return first, second
    end
    local f1, s1 = change(0.5) local f2, s2 = change(0.25)
    ok(f2 < 0.6 * f1, name .. ": slope has no jump " .. f1 .. " " .. f2)
    ok(s2 < 0.6 * s1, name .. ": second derivative has no jump " .. s1 .. " " .. s2)
    local u, v = map:toSource(mx + 1e-4, my) local u0, v0 = map:toSource(mx, my)
    ok(near((u - u0) / 1e-4, slope, slope * 0.02) and near(v, v0, 1e-6), name .. ": l'Hopital in the middle " .. (u - u0) / 1e-4)
    return least
end
local function middle(a, b, len) -- the place that is 0 on the endless line
    if a <= 0 then return 0 elseif b >= len then return len end
    local t = math.exp((math.log(a / (len - a)) + math.log(b / (len - b))) / 2)
    return len * t / (1 + t)
end
local L1, R1 = { x = 0, y = 500, w = 250, h = 300 }, { x = 470, y = 500, w = 250, h = 300 }
for _, c in ipairs{ { "floating", { key } }, { "split", { L1, R1 } }, { "corner", { { x = 420, y = 0, w = 300, h = 250 } } }, { "docked", { { x = 0, y = 700, w = 720, h = 300 } } } } do
    local map, k = M.gather(c[2], screen), c[2][1]
    local wide = #c[2] == 1 and 720 or 360
    local my = middle(k.y, k.y + k.h, 1000)
    if c[1] == "docked" then
        local worst = 0
        for y = 1, 999 do
            local u, v = map:toSource(300, y)
            local x2, y2 = map:toScreen(u, v)
            worst = math.max(worst, math.abs(x2 - 300), math.abs(y2 - y))
        end
        ok(worst < 1e-5, "docked: back")
    elseif c[1] == "floating" then smooth(c[1], map, 720, 1000, middle(k.x, k.x + k.w, wide), my, M.EPS)
    else
        local worst, least = 0, math.huge
        for x = 3, 717, 7 do for y = 3, 997, 7 do
            local x2, y2 = map:toScreen(map:toSource(x, y))
            worst = math.max(worst, math.abs(x2 - x), math.abs(y2 - y))
            least = math.min(least, M.at(map, x, y).N)
        end end
        ok(worst < 1e-5 and least > 0, c[1] .. ": back " .. worst)
        if c[1] == "split" then -- the seam between the halves
            local a, b, d = map:toSource(360 - 1e-2, 650), map:toSource(360, 650), map:toSource(360 + 1e-2, 650)
            ok(near((b - a) / 1e-2, 1, 1e-6) and near((d - b) / 1e-2, 1, 1e-6), "split: smooth where the halves meet")
        end
    end
    for t = 0, 720, 60 do
        local u, v = map:toSource(t, 1000)
        if k.y + k.h < 1000 then ok(near(v, 1000, 1e-6), c[1] .. ": lower edge stays") end
        u, v = map:toSource(t, 0)
        ok(near(v, 0, 1e-6), c[1] .. ": upper edge stays")
    end
    local sum, all, most = 0, 0, 0
    for x = 0.5, 719.5, 2 do for y = 0.5, 999.5, 2 do
        local a = M.at(map, x, y)
        if a then all = all + a.N ^ 2 * 4 if map:contains(x, y) then most = math.max(most, a.N) else sum = sum + a.N ^ 2 * 4 end end
    end end
    print(string.format("gather %-8s: quanta %.3f, hidden %.2f %% (covered %.1f %%), densest %.2f", c[1], all / 720000, sum / 7200,
        (function() local s = 0 for _i, r in ipairs(c[2]) do s = s + r.w * r.h end return s / 7200 end)(), most))
end
smooth("core", M.core(360, 500, 300, 0.5, 60), 720, 1000, 360, 500, 5 ^ 0.5)
local far = M.core(0, 0, 300, 0.5, 1)
ok(near(far:toSource(90000, 0) / (300 * (90000 / 300) ^ 0.5), 1, 1e-6), "core: far away as the source")

-- soft: least energy, one-to-one, also between two halves; round shapes; the thumb's circle; stretched shapes and their room
local function energy(map)
    local sum, most = 0, 0
    for x = 2, 718, 6 do for y = 2, 998, 6 do
        local _a, _b, _c, e = M.stress(map, x, y)
        if e and map:contains(x, y) then sum, most = sum + (e - 1) * 36 / 720000, math.max(most, e) end
    end end
    return sum, most
end
local disc = { { cx = -20, cy = 700, r = 230 }, { cx = 740, cy = 660, r = 200 } }
for _, c in ipairs{ { "floating", { key } }, { "split", { L1, R1 } }, { "thumbs", disc } } do
    local map = M.soft(c[2], screen)
    local worst, least = 0, math.huge
    for x = 3, 717, 21 do for y = 3, 997, 21 do
        local u, v = map:toSource(x, y)
        local x2, y2 = map:toScreen(u, v)
        worst = math.max(worst, math.abs(x2 - x), math.abs(y2 - y))
        local _u, _v, a, b, d, e = map:_at(x, y)
        least = math.min(least, a * e - b * d)
    end end
    ok(worst < 1e-4, c[1] .. " soft: back " .. worst)
    ok(least > 0, c[1] .. " soft: one-to-one " .. least)
    local e, most = energy(map)
    print(string.format("soft %-8s: energy %.3f, largest %.1f, steps %d", c[1], e, most, map.steps))
    if c[1] ~= "thumbs" then
        local g, high = energy(M.gather(c[2], screen))
        ok(e < g, c[1] .. " soft: less energy than gather " .. e .. " " .. g)
        print(string.format("     gather  : energy %.3f, largest %.1f", g, high))
    end
    if c[1] == "split" then -- the lines share the gap evenly: also those in its middle move
        local a, b, d = map:toScreen(300, 650), map:toScreen(360, 650), map:toScreen(420, 650)
        ok(near(b, 360, 0.01) and near(b - a, d - b, 0.1) and b - a < 30, "split soft: the middle takes its part " .. b - a)
    end
end
local turned = {}
for i = 0, 40 do local t = -1.2 + i / 40 turned[#turned + 1] = { -20 + 260 * math.cos(t) + math.sin(9 * i), 760 + 260 * math.sin(t) + math.cos(7 * i) } end
local thumb = M.arc(turned)
ok(near(thumb.cx, -20, 6) and near(thumb.cy, 760, 6) and near(thumb.r, 260, 6) and near(thumb.to - thumb.from, 1, 0.03), "the thumb's circle " .. thumb.r)
ok(M.arc{ { 0, 0 }, { 1, 1 }, { 2, 2 }, { 3, 3 }, { 4, 4 } } == nil, "a straight line is no arc")
local spots = M.along(thumb, 60, 9)
ok(#spots == 5 and near(math.sqrt((spots[2][1] - spots[1][1]) ^ 2 + (spots[2][2] - spots[1][2]) ^ 2), 60, 1e-6), "controls on the last line")
local wide, key_at = M.expand({ L1, R1 }, screen, 1e9)
ok(wide[1].x == 0 and wide[1].w == 360 and wide[2].x == 360 and wide[2].w == 360, "halves stretch up to each other")
ok(wide[1].y == 0 and wide[1].h == 1000 and M.expand({ L1, R1 }, screen, 10)[1].y == L1.y - 10, "and up to the edges of the screen, step by step")
ok(near((key_at(1, 25, 600)), 36) and near((key_at(2, 495, 600)), 396), "keys move apart")
for _, k in ipairs{ key, L1, R1 } do
    local at, edge, lines = M.fill(M.soft(k == key and { key } or { L1, R1 }, screen), k, q)
    local out = 0
    for i = 0, 20 do for j = 0, 20 do
        local x, y, c = k.x + 3 + (k.w - 6) * i / 20, k.y + 3 + (k.h - 6) * j / 20, false
        for e = 1, #edge do
            local a, b = edge[e], edge[e % #edge + 1]
            if (a[2] > y) ~= (b[2] > y) and x < (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2]) + a[1] then c = not c end
        end
        if not c then out = out + 1 end
    end end
    ok(out == 0, "the room holds the shape " .. out)
    local keys, touch, least, most = {}, 0, 9, 0
    for r = 1, 4 do for i = 1, 5 do
        local x, y, s = M.key(at, edge, i, r, 5, 4, k.w / 5 - 4, k.h / 4 - 4, k.w / 5, k.h / 4)
        keys[#keys + 1], least, most = { x, y, s * (k.w / 5 - 4) / 2, s * (k.h / 4 - 4) / 2 }, math.min(least, s), math.max(most, s)
    end end
    for i = 1, #keys do for j = i + 1, #keys do
        local a, b = keys[i], keys[j]
        if math.abs(a[1] - b[1]) < a[3] + b[3] and math.abs(a[2] - b[2]) < a[4] + b[4] then touch = touch + 1 end
    end end
    ok(touch == 0, "keys do not touch " .. touch)
    ok(most <= 1 and least > 0.5, "keys get smaller where the room is " .. least)
    print(string.format("keys: scale %.2f to %.2f", least, most))
    ok(near(lines[1] / q, math.floor(lines[1] / q + 0.5)) and near(lines[4] / q, math.floor(lines[4] / q + 0.5)), "its edge is a line of the grid")
end

-- space bent by hand, over the grid around the split keyboard
do
    local base, hand = M.soft({ L1, R1 }, screen), M.space(screen)
    local strokes, clock = { { { { 200, 700 } }, { { 420, 300 } }, 150 }, { { { 300, 800 }, { 360, 800 } }, { { 90, 640 }, { 690, 960 } }, 120 }, { { { 700, 500 } }, { { -90, 1200 } }, 60 } }, os.clock()
    for _, s in ipairs(strokes) do hand:pull(s[1], s[2], s[3]) end
    local all, way, small = M.chain(base, hand), 0, 9
    for u = 20, 700, 40 do for v = 20, 980, 40 do
        local x, y = all:toScreen(u, v)
        local a, b = hand:toSource(hand:toScreen(u, v))
        way = math.max(way, math.abs(a - u), math.abs(b - v))
        ok(x >= 0 and x <= 720 and y >= 0 and y <= 1000, "hand: stays on the screen")
        local x1, y1 = hand:toScreen(u + 0.01, v) local x2, y2 = hand:toScreen(u - 0.01, v)
        local x3, y3 = hand:toScreen(u, v + 0.01) local x4, y4 = hand:toScreen(u, v - 0.01)
        small = math.min(small, ((x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)) / 4e-4)
    end end
    ok(small > 0, "hand: nothing folds " .. small) ok(way < 1e-3, "hand: way back " .. way)
    local kept = M.space(screen, hand.steps)
    ok(kept:toScreen(300, 700) == hand:toScreen(300, 700), "hand: kept as it was left")
    print(("hand: %d steps, smallest area %.1e, way back %.1e px, %.1f s for all checks"):format(#hand.steps, small, way, os.clock() - clock))
    clock = os.clock()
    local new = hand:pull({ { 300, 600 } }, { { 306, 595 } }, 120)
    for i = 1, 5000 do hand:move(new, i % 720, i % 1000) end
    print(("hand: one movement of the finger for 5000 places %.1f ms"):format((os.clock() - clock) * 1000))
end

-- icons: their size follows the quantum around them, and no two of them touch
ok(M.scale(nil, 80, 80, 80) == 1, "flat: normal size")
do
    local half = { toScreen = function(_, u, v) return u / 2, v end }
    ok(near(M.scale(half, 80, 80, 40), 0.5), "half a quantum: half the size")
end
for name, shapes in pairs{ floating = { key }, split = { L1, R1 }, thumbs = disc } do
    local map, list, small, large, hit, under, over = M.soft(shapes, screen), {}, 9, 0, 0, 0, 0
    for u = 40, 680, 80 do for v = 40, 960, 80 do
        local x, y = map:toScreen(u, v)
        local s = M.scale(map, u, v, 80)
        small, large = math.min(small, s), math.max(large, s)
        list[#list + 1] = { x, y, s * 80 * 0.55 / 2 } -- an icon takes 55 % of its cell
        if not map:contains(x, y) then under = under + 1 end
        local h, covered = s * 22, false
        for a = -h, h, h / 4 do for b = -h, h, h / 4 do
            if x + a > 0 and x + a < 720 and not map:contains(x + a, y + b) then covered = true end
        end end
        if covered then over = over + 1 end
    end end
    for i = 1, #list do for j = i + 1, #list do
        local a, b = list[i], list[j]
        if math.max(math.abs(a[1] - b[1]), math.abs(a[2] - b[2])) < a[3] + b[3] then hit = hit + 1 end
    end end
    ok(large <= 1, name .. ": never larger than normal")
    ok(hit == 0, name .. ": icons do not touch " .. hit)
    print(string.format("icons %-8s: scale %.2f to %.2f, %d of %d touch, %d hidden, %d partly covered", name, small, large, hit, #list, under, over))
end

-- the endless plane, alone and with a pinned icon
for _, c in ipairs{ { 360, 500 }, { 430, 680 } } do
    local p = M.plane(screen, c[1], c[2], 1000, -300)
    local x, y = p:toScreen(1000, -300)
    ok(near(x, c[1], 1e-9) and near(y, c[2], 1e-9), "plane: the hand's place")
    local worst, last, most, columns = 0, 0, 0, 0
    for u = -2000, 4000, 40 do
        x, y = p:toScreen(u, u - 1300)
        local a, b = p:toSource(x, y)
        if x > 1 and x < 719 and y > 1 and y < 999 then worst = math.max(worst, math.abs(a - u), math.abs(b - u + 1300)) end
        ok(x > last and x < 720, "plane: in order and on the screen")
        last = x
        local s = M.scale(p, u, u - 1300, 40)
        most = math.max(most, s)
        if s * 40 > 3 then columns = columns + 1 end
    end
    ok(worst < 1e-6, "plane: back " .. worst) ok(most <= 1, "plane: scale at most 1")
    p:hold(1000, -300, 200, 300)
    x, y = p:toScreen(1000, -300)
    ok(near(x, 200, 1e-9) and near(y, 300, 1e-9), "plane: what is held stays under the finger")
    print("plane: places larger than 3 px along the diagonal: " .. columns)
end
do -- zero = infinity: one round returns, and the seam is differentiable (first and second derivative the same on both sides)
    local P = 3200
    for _, period in ipairs{ P, false } do
        local p = M.plane(screen, 430, 680, 0, 0, period or nil, period or nil)
        if period then
            for t = -1500, 1500, 100 do
                local x, y = p:toScreen(t, t)
                local a, b = p:toScreen(t + P, t - 2 * P)
                ok(near(x, a, 1e-7) and near(y, b, 1e-7), "ring: back after one round")
            end
        end
        -- roll by 300 px of the source; how the places near the seam move on the screen
        local q = M.plane(screen, 430, 680, 300, 0, period or nil, period or nil)
        local function roll(x) return (q:toScreen(p:toSource((x + 720) % 720, 500)) + 360) % 720 - 360 end
        local z = roll(1e-6)
        local h = 0.5
        local r1, r2, l1, l2 = roll(h), roll(2 * h), roll(-h), roll(-2 * h)
        local right, left = (4 * r1 - r2 - 3 * z) / (2 * h), (3 * z - 4 * l1 + l2) / (2 * h)
        ok(near(right, left, 1e-4), "ring: slope on both sides of infinity " .. right .. " " .. left)
        print(("ring: slope at infinity %.6f from the right, %.6f from the left"):format(right, left))
    end
    -- the whole endless line is exactly W long
    local p, sum = M.plane(screen), 0
    for t = -200000, 199999, 1 do sum = sum + 1 / (1 + (math.pi * (t + 0.5) / 720) ^ 2) end
    ok(near(sum, 720, 0.6), "ring: length " .. sum)
end
do
    local p = M.plane(screen)
    local both = M.chain(p, M.soft({ { x = 100, y = 480, w = 40, h = 40 } }, screen))
    local worst = 0
    for x = 15, 705, 30 do for y = 15, 985, 30 do
        local u, v = both:toSource(x, y)
        local a, b = both:toScreen(u, v)
        worst = math.max(worst, math.abs(a - x), math.abs(b - y))
    end end
    ok(worst < 1e-3, "plane and pin: back " .. worst)
end

do -- stress that goes frame by frame: no line folds in any frame, and 5 sigma is the softest sheet itself
    local mesh = M.MESH
    M.MESH = 40
    for name, shapes in pairs{ halves = { { x = 0, y = 760, w = 300, h = 240 }, { x = 420, y = 760, w = 300, h = 240 } }, floating = { { cx = 300, cy = 420, r = 110 } } } do
        local best, f, least, t = M.soft(shapes, screen), M.soft(shapes, screen, true), 1, os.clock()
        local spent = 0
        while not f:relaxed() and f.frame < 40000 do
            local a = os.clock()
            f:sweep(f.frame < 100 and 5 or 500)
            spent = spent + os.clock() - a
            for x = 3, 717, 34 do for y = 3, 997, 33 do
                local _u, _v, a1, b1, c1, d1 = f:_at(x, y)
                least = math.min(least, a1 * d1 - b1 * c1)
            end end
        end
        local off = 0
        for i = 1, f.nx * f.ny do off = math.max(off, math.abs(f.u[i] - best.u[i]), math.abs(f.v[i] - best.v[i])) end
        ok(f:relaxed() and off < 0.001 and off <= f.left + 1e-9, "sweep: ends at the softest sheet " .. off)
        ok(least > 0, "sweep: nothing folds " .. least)
        local half = M.soft(shapes, screen, true):sweep(300)
        local whole, rest = M.soft(shapes, screen, true):sweep(700), M.soft(shapes, screen, half):sweep(400)
        ok(near(whole.u[900], rest.u[900], 1e-12) and rest.frame == 700, "sweep: goes on where it was")
        print(("sweep, %s: %d frames to 5 sigma, %.4f ms each, off %.1e px, smallest area %.1e"):format(name, f.frame, spent * 1000 / f.frame, off, least))
    end
    M.MESH = mesh
end

do -- bodies as large as their shares, and the lines between them
    local shares = { 0.05, 0.4, 0.13, 0.25, 0.01, 0.16 }
    local c = M.pack(shares, screen, 50, { x = 720, y = 1000 }, 18)
    ok(#c == 6, "pack: all of them")
    for i = 1, 6 do for j = i + 1, 6 do ok((c[i].cx - c[j].cx) ^ 2 + (c[i].cy - c[j].cy) ^ 2 >= (c[i].r + c[j].r) ^ 2, "pack: none over another") end end
    ok(near((c[2].r / c[4].r) ^ 2, 0.4 / 0.25, 1e-9), "pack: area = share")
    local t = os.clock()
    local map = M.soft(c, screen, nil, 65)
    local C = map:crossings(50)
    local D = M.dots(C, 18, { { c[2].cx, c[2].cy, 30 } })
    print(("bodies: %d crossings, %d dots seen, %.0f ms"):format(#C, #D, 1000 * (os.clock() - t)))
    local off, close, flat = 0, 1e9, M.soft({}, screen, true, 65):crossings(50)
    for _i, p in ipairs(C) do -- how far from its crossing, in pixels of the screen
        local u, v, ux, uy, vx, vy = map:_at(p[1], p[2])
        local function beside(f, x, y) return math.abs(f - 50 * math.floor(f / 50 + 0.5)) / math.sqrt(x * x + y * y) end
        off = math.max(off, beside(u, ux, uy), beside(v, vx, vy))
    end
    for i, p in ipairs(D) do for k = i + 1, #D do close = math.min(close, (p[1] - D[k][1]) ^ 2 + (p[2] - D[k][2]) ^ 2) end end
    ok(#flat == 14 * 19 and #M.dots(flat, 18) == 14 * 19 and #D < #C and off < map.hx, "dots: on the crossings, px " .. off .. " " .. #flat)
    ok(close >= 18 ^ 2, "dots: none crowds another")
end
do -- the lens of two fingers
    for _i, g in ipairs{ { 100, 300 }, { 300, 60 } } do
        local s = M.space(screen)
        local new = s:lens({ { 400 - g[1], 500 }, { 400 + g[1], 500 } }, { { 400 - g[2], 500 }, { 400 + g[2], 500 } })
        local x, y = s:toScreen(400, 500)
        local z = s:toScreen(400.01, 500)
        local _x, z2 = s:toScreen(400, 500.01)
        z = math.sqrt((z - x) * (z2 - y)) / 0.01
        print(("lens: %d steps, middle %.3f times as large, moved by %.1e px, fingers %.3f"):format(#new, z, x - 400, g[2] / g[1]))
        ok(math.abs(z / g[2] * g[1] - 1) < 0.02 and near(x, 400, 0.01) and near(y, 500, 0.01) and (g[2] < g[1] or s:enlarged(new, 400, 500) >= z), "lens: middle as much larger as the fingers " .. z)
        local back, least = 0, 1
        for u = 0, 720, 45 do for v = 0, 1000, 50 do
            local a, b = s:toScreen(u, v)
            local e, f = s:toSource(a, b)
            back = math.max(back, math.abs(e - u), math.abs(f - v))
            local a1, b1 = s:toScreen(u + 1e-3, v)
            local a2, b2 = s:toScreen(u, v + 1e-3)
            least = math.min(least, ((a1 - a) * (b2 - b) - (b1 - b) * (a2 - a)) * 1e6)
            if u == 0 or u == 720 then ok(near(a, u, 1e-9), "lens: the edge stays") end
        end end
        ok(back < 1e-5 and least > 0, "lens: back " .. back .. ", smallest area " .. least)
    end
end

local cx, cy, mass = M.centre(4, 4, function(x, y) return (x == 0 or y == 3) and 1 or 0 end) -- an L
ok(near(cx, (4 * 0.5 + 1.5 + 2.5 + 3.5) / 7) and near(cy, (0.5 + 1.5 + 2.5 + 4 * 3.5) / 7) and mass == 7, "centre of an L")
ok(M.centre(3, 3, function() return 0 end) == nil, "nothing has no centre")
local px, py = M.place(nil, 80, 120, cx, cy)
ok(math.abs(px + cx - 80) <= 0.5 and math.abs(py + cy - 120) <= 0.5, "the centre stands on the crossing")

local ring = M.dashes(M.circle(0, 0, 80), 0, 2 * math.pi * 80, 4)
local last, first = ring[#ring], ring[1]
ok(near(#ring, math.floor(2 * math.pi * 20 + 0.5)), "ring: whole number of dashes")
ok(near(math.sqrt((last[3] - first[1]) ^ 2 + (last[4] - first[2]) ^ 2), 2, 0.05), "ring closes")
local d = M.dashes(M.line(rows, "v", 600), 0, 720, 8)
ok(near(d[1][3] - d[1][1], 4 * 440 / 720, 1e-6), "dashes shorten with the density")
local s = M.shared({ { 40, 80 }, { 40, 120 }, { 80, 200 }, { 50, 80 } }, q)
ok(#s.u == 1 and s.u[1] == 1 and #s.v == 1 and s.v[1] == 2, "only lines that two places stand on")
print(n - bad .. "/" .. n .. " ok") os.exit(bad == 0 and 0 or 1)
