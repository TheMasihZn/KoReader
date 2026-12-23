-- luajit tools/corridor/lens_test.lua   (from the repository's folder)
package.path = "frontend/?.lua;" .. package.path
local Lens = require("apps/kos/lens")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL " .. what) end end
math.randomseed(7)

-- there and back again, one-to-one, inside the free space
local function roundTrips(name, map, count)
    local worst, out, lost = 0, 0, 0
    local s, b = map.source, map.bounds
    for _ = 1, count do
        local sx, sy = s.x + math.random() * s.w, s.y + math.random() * s.h
        local x, y = map:toScreen(sx, sy)
        if not map:contains(x, y) then out = out + 1 else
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
ok(Lens.forKeyboard({ mode = "split", visible = true, rect = band, gap = { x = 634, y = 1400, w = 544, h = 600 } }, screen).kind == "gap", "split: gap")
ok(Lens.forKeyboard({ mode = "floating", visible = true, rect = places.middle }, screen).kind == "hole", "floating: hole")
local pad = Lens.forKeyboard({ mode = "split", visible = true, rect = band, gap = { x = 634, y = 1400, w = 544, h = 600 } }, screen, { { x = 634, y = 1700, w = 544, h = 300 } })
roundTrips("half of the gap holds a touchpad", pad, 5000)
ok(pad.bounds.h == 300 and not pad:contains(900, 1750), "the touchpad's place is left alone")
ok(Lens.forKeyboard({ mode = "split", visible = true, rect = band, gap = { x = 634, y = 1400, w = 544, h = 600 } }, screen, { { x = 634, y = 1400, w = 544, h = 600 } }) == nil, "a full gap: nothing bent")
local kept = Lens.reachRect(places.middle, screen, 0.6, { { x = 400, y = 500, w = 800, h = 380 } })
ok(kept.y == 880 and kept.x == 0 and kept.h > 580, "a dialog above the keyboard stays straight")
roundTrips("beside a dialog", Lens.hole(places.middle, kept), 5000)
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
