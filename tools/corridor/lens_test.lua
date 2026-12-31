-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/lens_test.lua   (from the repository's folder)
package.path = "frontend/?.lua;" .. package.path
local Lens = require("apps/kos/lens")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL " .. what) end end
math.randomseed(7)

-- there and back again, one-to-one, inside the free space
local function roundTrips(name, map, count)
    local worst, out, lost, hidden = 0, 0, 0, 0
    local s, b = map.source, map.bounds
    for _ = 1, count do
        local sx, sy = s.x + math.random() * s.w, s.y + math.random() * s.h
        local x, y = map:toScreen(sx, sy)
        if not map:contains(x, y) then
            if map.kind == "gap" then out = out + 1 else hidden = hidden + 1 end
        else
            local qx, qy = map:toSource(x, y)
            worst = math.max(worst, math.abs(qx - sx), math.abs(qy - sy))
        end
        local px, py = b.x + math.random() * b.w, b.y + math.random() * b.h
        if map:contains(px, py) then
            local ux, uy = map:toSource(px, py)
            local rx, ry = map:toScreen(ux, uy)
            if not rx then lost = lost + 1 else worst = math.max(worst, math.abs(rx - px), math.abs(ry - py)) end
        end
    end
    ok(worst < 1e-3, name .. ": back at the same place, worst " .. worst)
    ok(out == 0, name .. ": " .. out .. " places land on the keyboard")
    ok(hidden < count * 0.012, name .. ": " .. hidden .. " of " .. count .. " places are behind the keyboard's round corners")
    ok(lost == 0, name .. ": " .. lost .. " places lost")
end

local band = { x = 0, y = 1400, w = 1812, h = 600 }
local function rows(f) local t = {} for i = 1, band.h do t[i] = f(i - 0.5) end return t end
local shapes = {
    rectangle = rows(function() return { { 634, 1178 } } end),
    circle = rows(function(y) local r = math.sqrt(300 ^ 2 - (y - 300) ^ 2) return { { 906 - r, 906 + r } } end),
    ["two pieces"] = rows(function(y) return y < 200 and { { 100, 300 }, { 800, 1000 } } or { { 700, 1100 } } end),
    ["rows without room"] = rows(function(y) return (y > 100 and y < 200 or y > 500) and {} or { { 600, 900 } } end),
}
for name, r in pairs(shapes) do
    local m = Lens.gap(band, r)
    roundTrips("gap " .. name, m, 20000)
    -- equal area: a part of the picture gets the same share of the free space, whatever part it is
    local inside, all = 0, 0
    for i, row in ipairs(r) do for _, p in ipairs(row) do
        for x = p[1] + 0.5, p[2], 4 do
            local sx, sy = m:toSource(x, band.y + i - 0.5)
            all = all + 1
            if sx < 453 and sy < 1550 then inside = inside + 1 end -- a quarter of the width and of the height
        end
    end end
    ok(math.abs(inside / all - 1 / 16) < 0.004, "gap " .. name .. ": equal area, " .. inside / all)
end
ok(Lens.gap(band, rows(function() return {} end)) == nil, "no free space: no mapping")

local free = Lens.freeRows({ x = 0, y = 0, w = 100, h = 4 }, { { x = 0, y = 0, w = 30, h = 4 }, { x = 70, y = 2, w = 30, h = 2 } })
ok(#free[1] == 1 and free[1][1][1] == 30 and free[1][1][2] == 100, "free rows: above the right half")
ok(free[3][1][1] == 30 and free[3][1][2] == 70, "free rows: between the halves")
ok(#Lens.freeRows({ x = 0, y = 0, w = 9, h = 1 }, { { x = 0, y = 0, w = 9, h = 1 } })[1] == 0, "free rows: all covered")

local screen = { x = 0, y = 0, w = 1812, h = 2176 }
local places = {
    middle = { x = 300, y = 900, w = 1200, h = 560 },
    ["bottom edge"] = { x = 300, y = 1616, w = 1200, h = 560 },
    corner = { x = 0, y = 1616, w = 1200, h = 560 },
    ["nearly at the edge"] = { x = 3, y = 1610, w = 1200, h = 560 },
    ["full width"] = { x = 0, y = 900, w = 1812, h = 560 },
    small = { x = 1000, y = 200, w = 60, h = 60 },
}
for name, k in pairs(places) do
    for _, reach in ipairs{ 0.3, 0.6, 9 } do
        local m = Lens.hole(k, Lens.reachRect(k, screen, reach))
        roundTrips("hole " .. name .. " " .. reach, m, 20000)
        -- nothing moves at the outer edge
        local o = m.bounds
        for i = 0, 40 do
            local x, y = o.x + o.w * i / 40.001, o.y + 1e-7
            if o.y > 0 or k.y > 0 then
                local sx, sy = m:toSource(x, y)
                if o.y < k.y then ok(math.abs(sx - x) + math.abs(sy - y) < 0.01, "hole " .. name .. ": still at the edge") end
            end
        end
    end
end
-- along a ray the source never goes back
local m = Lens.hole(places.middle, Lens.reachRect(places.middle, screen, 0.6))
local last = -1
for y = m.shape.y, m.bounds.y + 1, -1 do
    local _, sy = m:toSource(m.cx, y - 0.001)
    ok(m.cy - sy > last, "hole: one direction only") last = m.cy - sy
end
ok(Lens.hole(screen, screen) == nil, "a shape as big as the screen: no mapping")

ok(Lens.forKeyboard({ mode = "docked", visible = true, rect = band }, screen) == nil, "docked: nothing bent")
ok(Lens.forKeyboard({ mode = "split", visible = false, rect = band, gap = band }, screen) == nil, "closed: nothing bent")
ok(Lens.forKeyboard({ mode = "split", visible = true, rect = band, gap = { x = 634, y = 1400, w = 544, h = 600 } }, screen).kind == "gap", "split: straight into the gap")
ok(Lens.forKeyboard({ mode = "split", visible = true, see_through = true, rect = band, gap = { x = 634, y = 1400, w = 544, h = 600 } }, screen) == nil, "transparent: nothing bent")
ok(Lens.forKeyboard({ mode = "floating", visible = true, rect = places.middle }, screen).kind == "gap", "floating: straight beside it")
ok(Lens.forKeyboard({ mode = "floating", smooth = true, visible = true, rect = places.middle }, screen).kind == "hole", "floating, smooth: hole")
ok(Lens.forKeyboard({ mode = "floating", visible = true, rect = { x = 60, y = 900, w = screen.w - 120, h = 500 } }, screen).kind == "hole", "no room beside it: hole")
do
    local k = { x = 700, y = 1300, w = 900, h = 500 }
    local m = Lens.forKeyboard({ mode = "floating", visible = true, rect = k }, screen, nil, { { x = 0, y = 1400, w = 300, h = 200 }, { x = 0, y = 100, w = 1800, h = 300 } })
    ok(m.kind == "gap" and m.source.x == 300 and m.source.y == 1300 and m.source.h == 500, "a dialog beside it stays as it is")
    roundTrips("straight beside a floating keyboard", m, 5000)
end
local pad = Lens.forKeyboard({ mode = "split", visible = true, rect = band, gap = { x = 634, y = 1400, w = 544, h = 600 } }, screen, { { x = 634, y = 1700, w = 544, h = 300 } })
roundTrips("half of the gap holds a touchpad", pad, 5000)
ok(pad.kind == "gap" and pad.bounds.y + pad.bounds.h == 1700 and not pad:contains(900, 1750), "the touchpad's place is left alone")
ok(Lens.forKeyboard({ mode = "split", visible = true, rect = band, gap = { x = 634, y = 1400, w = 544, h = 600 } }, screen, { { x = 634, y = 1400, w = 544, h = 600 } }) == nil, "a full gap: nothing bent")
local kept = Lens.reachRect(places.middle, screen, 0.6, { { x = 400, y = 500, w = 800, h = 380 } })
ok(kept.y == 880 and kept.x == 0 and kept.h > 580, "a dialog above the keyboard stays straight")
roundTrips("beside a dialog", Lens.hole(places.middle, kept), 5000)

-- Differentiable: on straight ways the largest change of place and of speed from step to step must fade
-- with the step. A jump keeps the first, a crease keeps the second.
local function change(map, d, ways)
    math.randomseed(5)
    local s, place, speed = map.source, 0, 0
    for _ = 1, ways do
        local ax, ay = s.x + math.random() * s.w, s.y - 60 + math.random() * (s.h + 50)
        local t = math.random() * 2 * math.pi
        local px, py, vx, vy
        for i = 0, 120 / d do
            local x, y = ax + math.cos(t) * i * d, ay + math.sin(t) * i * d
            -- not over the edge of the screen, nor through the pole, which is seen on all sides of the shape
            if x > s.x and x < s.x + s.w and y < s.y + s.h - 1
                and (map.kind ~= "pair" or math.min(math.abs(x - map.one.cx) + math.abs(y - map.one.cy),
                    math.abs(x - map.two.cx) + math.abs(y - map.two.cy)) > 150)
                and (map.kind ~= "hole" or math.abs(x - map.cx) + math.abs(y - map.cy) > 150) then
                local a, b = map:toScreen(x, y)
                a, b = a or x, b or y
                if px then
                    local ux, uy = (a - px) / d, (b - py) / d
                    place = math.max(place, math.abs(a - px) + math.abs(b - py))
                    if vx then speed = math.max(speed, math.abs(ux - vx) + math.abs(uy - vy)) end
                    vx, vy = ux, uy
                end
                px, py = a, b
            else
                px, vx = nil, nil
            end
        end
    end
    return place, speed
end
local whole = { x = 634, y = 1400, w = 544, h = 600 }
local function split(rect, gap, covered, keep)
    return Lens.forKeyboard({ mode = "split", visible = true, rect = rect, gap = gap, smooth = true }, screen, covered, keep)
end
local smooth = {
    split = split(band, whole),
    ["split, off centre"] = split({ x = 0, y = 1280, w = 1812, h = 720 }, { x = 634, y = 1280, w = 482, h = 720 }),
    ["split, keys at the end of the gap"] = split(band, whole, { { x = 634, y = 1800, w = 544, h = 200 } }),
    ["split, a dialog above"] = split(band, whole, nil, { { x = 400, y = 900, w = 900, h = 420 } }),
    ["split, narrow phone"] = Lens.forKeyboard({ mode = "split", smooth = true, visible = true, rect = { x = 0, y = 1150, w = 720, h = 550 },
        gap = { x = 250, y = 1150, w = 220, h = 550 } }, { x = 0, y = 0, w = 720, h = 1700 }),
    hourglass = Lens.bridge(band, whole, 400, function(y)
        local r = 272 * (0.675 + 0.325 * math.cos(2 * math.pi * (y - 1400) / 600))
        return 906 - r, 906 + r
    end),
    floating = Lens.forKeyboard({ mode = "floating", smooth = true, visible = true, rect = { x = 700, y = 1300, w = 900, h = 500 } }, screen),
    ["floating at the edge"] = Lens.forKeyboard({ mode = "floating", smooth = true, visible = true, rect = { x = 612, y = 1476, w = 1200, h = 700 } }, screen),
}
local lh, rh = { x = 0, y = 1100, w = 634, h = 600 }, { x = 1178, y = 1476, w = 634, h = 700 }
smooth["halves apart"] = Lens.forKeyboard({ mode = "apart", smooth = true, visible = true, halves = { lh, rh } }, screen)
smooth["halves above each other"] = Lens.pair({ x = 500, y = 400, w = 634, h = 500 }, { x = 700, y = 1200, w = 634, h = 500 }, screen)
ok(Lens.forKeyboard({ mode = "apart", visible = true, rect = band, gap = whole, halves = { { x = 0, y = 1400, w = 634, h = 600 },
    { x = 1178, y = 1400, w = 634, h = 600 } } }, screen).kind == "gap", "halves still in their places: straight into the gap")
ok(Lens.pair(lh, { x = 600, y = 1300, w = 300, h = 300 }, screen) == nil, "halves on each other: nothing bent")
for name, map in pairs(smooth) do
    if map.kind == "pair" then roundTrips(name, map, 20000) end
    if map.kind == "bridge" then
        roundTrips("bridge " .. name, map, 20000)
        local o, s, empty = map.bounds, map.source, 0
        for _ = 1, 20000 do -- every free place shows something
            local x, y = o.x + math.random() * o.w, o.y + math.random() * o.h
            if map:contains(x, y) then
                local u, v = map:toSource(x, y)
                if u < s.x - 1e-6 or u > s.x + s.w + 1e-6 or v < s.y - 1e-6 or v > s.y + s.h + 1e-6 then empty = empty + 1 end
            end
        end
        ok(empty == 0, "bridge " .. name .. ": " .. empty .. " empty places")
    end
    local p1, v1 = change(map, 0.5, 150)
    local p2, v2 = change(map, 0.05, 150)
    ok(p2 < p1 * 0.15, ("%s: no jump, %.3f then %.3f"):format(name, p1, p2))
    ok(v2 < v1 * 0.2, ("%s: no crease, %.4f then %.4f"):format(name, v1, v2))
end
local p1 = change(Lens.gap(band, shapes.rectangle), 0.5, 150)
local p2 = change(Lens.gap(band, shapes.rectangle), 0.05, 150)
ok(p2 > p1 * 0.5, "this test sees the jump of the plain gap")
ok(split(band, whole, { { x = 634, y = 1400, w = 544, h = 100 } }).kind == "gap", "a gap closed at the top: no bridge")
ok(smooth["split, a dialog above"].bounds.y >= 1320, "a dialog above the split keyboard stays straight")

for name, map in pairs{
    fill = Lens.forKeyboard({ mode = "split", visible = true, seam = 40, rect = band, gap = whole }, screen),
    ["fill above keys"] = Lens.forKeyboard({ mode = "split", visible = true, seam = 40, rect = band, gap = whole }, screen, { { x = 634, y = 1700, w = 544, h = 300 } }),
    same = Lens.strip(band, whole, 40, "same"), next = Lens.strip(band, whole, 40, "next"),
} do
    roundTrips("strip " .. name, map, 20000)
    ok(map.kind == "strip" and map.source.y == band.y, "strip " .. name .. ": nothing above the keyboard is touched")
    -- the page's last row and the projection's first row are the same row
    local worst = 0
    for x = 1, 1811, 30 do
        local sx, sy = map:toScreen(x, band.y + 1e-6)
        worst = math.max(worst, math.abs(sx - x), math.abs(sy - band.y))
    end
    ok(worst < 0.01, "strip " .. name .. ": joined to the page: " .. worst)
    -- a way straight down: the largest step shrinks with the step
    local function step(d)
        local most, px, py = 0, nil, nil
        for s = 0, 200, d do
            local x, y = map:toScreen(3, band.y + s)
            if px then most = math.max(most, math.sqrt((x - px) ^ 2 + (y - py) ^ 2)) end
            px, py = x, y
        end
        return most
    end
    ok(step(0.1) < step(1) * 0.15, "strip " .. name .. ": no jump")
end
do -- "same" and "next" keep the proportions everywhere, also inside the strip (in its middle column)
    local map = Lens.strip(band, whole, 40, "next")
    for s = 5, map.source.h - 5, 61 do
        local x0, y0 = map:toScreen(905, band.y + s)
        local x1 = map:toScreen(907, band.y + s)
        local _, y1 = map:toScreen(905, band.y + s + 0.01)
        ok(math.abs((x1 - x0) / 2 - (y1 - y0) / 0.01) < 1e-3, "in proportion at " .. s)
    end
    ok(map.source.h > band.h * 3, "next: shows " .. map.source.h .. " rows")
end
do
    local map = Lens.forKeyboard({ mode = "apart", visible = true, halves = { lh, rh } }, screen)
    roundTrips("halves apart, straight", map, 20000)
    ok(map.bounds.y == 1100 and map.source.y == 1100, "halves apart: nothing above them is touched")
    local x, y = map:toScreen(906.5, 1200.5) -- only the left half is in this row
    ok(math.abs(y - 1200.5) < 1e-6 and math.abs(x - (634 + 906.5 * (1812 - 634) / 1812)) < 1e-6, "each row stays in its row")
    ok(Lens.rows({ { x = 0, y = 100, w = 1700, h = 300 } }, screen) == nil, "too little room beside it: nothing moved")
end

-- without `smooth` nothing above the keyboard changes, and lines in the gap stay straight, evenly small
do
    local map = Lens.forKeyboard({ mode = "split", visible = true, rect = band, gap = whole }, screen)
    ok(map.bounds.y >= band.y and map.source.y == band.y, "nothing above the keyboard is touched")
    local off = 0
    for y = band.y + 3, band.y + band.h - 3, 37 do for x = 5, 1805, 50 do
        local sx, sy = map:toScreen(x + 0.5, y + 0.5)
        off = math.max(off, math.abs(sx - whole.x - (x + 0.5) * whole.w / band.w), math.abs(sy - y - 0.5))
    end end
    ok(off < 0.01, "straight and even: " .. off)
end

-- the lens across the gap: open in the middle, dense beside the keys, the same way on both sides
do
    local map = smooth["split, off centre"]
    local m = map.mouth
    local middle = map.source.x + map.source.w * map.m
    local seen = map:toScreen(middle, 1900)
    ok(math.abs((seen - m.x) / m.w - map.m) < 1e-9, "the middle of the lens is seen in the middle of the gap")
    local open = map:scaleAt(middle, 1900)
    local dense = map:scaleAt(map.source.x + 5, 1900)
    ok(open > 1.5 * m.w / 1812 and dense < 0.5 * m.w / 1812, ("open %.3f, dense %.3f"):format(open, dense))
    local last = 0
    for d = 0, 800, 20 do
        local a = map:scaleAt(middle + d, 1900)
        ok(d == 0 or a < last + 1e-9, "denser and denser towards the keys") last = a
    end
    -- the pointer: in the gap it keeps its speed in the source, so it is seen slower; never much faster than normal
    ok(Lens.pace(map, middle, 1900, 1, 0) == 1 and Lens.pace(map, 300, map.y0 - 100, 0, 1) == 1, "pace: nothing to hold back")
    local fastest, before, jump = 0, nil, 0
    for y = map.y0 + 1, 1990, 0.25 do
        local f = Lens.pace(map, 60, y, 0, 1)
        local ax, ay = map:toScreen(60, y - 0.5)
        local bx, by = map:toScreen(60, y + 0.5)
        fastest = math.max(fastest, f * math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2))
        if before then jump = math.max(jump, math.abs(f - before)) end
        before = f
    end
    ok(fastest < 1.2, "a pointer on its way in is never faster than 1.2 times its speed: " .. fastest)
    ok(jump < 0.02, "pace changes smoothly: " .. jump)
end

-- the pointer that changes sides
local p, v, fastest, past = 0, 300, 0, 0
for _ = 1, 2000 do
    local q, u = Lens.glide(p, v, 500, 0.001)
    fastest = math.max(fastest, math.abs((q - p) / 0.001 - v))
    past = math.max(past, q - 500)
    p, v = q, u
end
ok(past < 1e-9, "glide does not swing past")
ok(fastest < 200, "glide begins with the speed the pointer had, " .. fastest)
ok(math.abs(p - 500) < 1e-6 and math.abs(v) < 1e-4, "glide arrives")
local a, av = Lens.glide(0, 300, 500, 0.1)
local b, bv = 0, 300
for _ = 1, 10 do b, bv = Lens.glide(b, bv, 500, 0.01) end
ok(math.abs(a - b) < 1e-9 and math.abs(av - bv) < 1e-7, "glide is the same at any frame rate")
-- the straight mappings as rectangles: every place of them comes from where the mapping says, and together they are all of it
do
    local band = { x = 0, y = 1200, w = 1812, h = 700 }
    local halves = { { x = 0, y = 1200, w = 560, h = 700 }, { x = 1252, y = 1200, w = 560, h = 700 } }
    local touchpad = { { x = 0, y = 1200, w = 560, h = 700 }, { x = 1252, y = 1200, w = 560, h = 700 }, { x = 560, y = 1700, w = 500, h = 200 } }
    local apart = { { x = 100, y = 900, w = 500, h = 400 }, { x = 1200, y = 1100, w = 500, h = 400 } }
    local maps = {
        gap = Lens.gap(band, Lens.freeRows(band, halves)), beside = Lens.gap(band, Lens.freeRows(band, touchpad)),
        rows = Lens.rows(apart, { x = 0, y = 0, w = 1812, h = 2000 }),
        strip = Lens.strip(band, { x = 560, y = 1200, w = 692, h = 700 }, 40),
        same = Lens.strip(band, { x = 560, y = 1200, w = 692, h = 700 }, 40, "same"),
    }
    for name, map in pairs(maps) do
        local cells, worst, area, free = Lens.cells(map), 0, 0, 0
        for _, c in ipairs(cells) do
            area = area + c.d.w * c.d.h
            for i = 0, 4 do for j = 0, 4 do
                local fx, fy = 0.02 + 0.24 * i, c.d.h <= 1 and 0.5 or 0.02 + 0.24 * j -- (in one pixel row its middle)
                local x, y = map:toSource(c.d.x + c.d.w * fx, c.d.y + c.d.h * fy)
                if x then worst = math.max(worst, math.abs(x - c.s.x - c.s.w * fx), math.abs(y - c.s.y - c.s.h * fy)) end
            end end
        end
        for y = map.bounds.y, map.bounds.y + map.bounds.h - 1 do
            for _, q in ipairs(map.rows and map.rows[y - map.band.y + 1] or map:_free(y + 0.5)) do free = free + q[2] - q[1] end
        end
        ok(worst < 6, name .. ": rectangles are right to 6 pixels of the picture: " .. worst)
        ok(math.abs(area / free - 1) < 0.01, name .. ": they fill the free room: " .. area / free)
        ok(#cells <= 60, name .. ": few rectangles: " .. #cells)
    end
    ok(#Lens.cells(maps.gap) == 1 and Lens.cells(maps.gap)[1].d.w == 692, "an open gap is one rectangle")
    ok(Lens.cells(Lens.hole({ x = 500, y = 500, w = 300, h = 200 }, { x = 0, y = 0, w = 1800, h = 1800 })) == nil and Lens.cells(nil) == nil, "a bent one is none")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
