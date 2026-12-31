-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit, from the repository root: tests/kos/blueprinttest.lua (functions/blueprint.function has the same numbers in words)
package.path = "frontend/?.lua;" .. package.path
local B = require("apps/kos/blueprint")
local n = 0
local function near(a, b, what) n = n + 1 assert(math.abs(a - b) < 1e-6, what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end
local function ok(c, what) n = n + 1 assert(c, what) end
local sheet, room = { w = 400, h = 800 }, { w = 400, h = 800 }

local p = B.zoomAt(B.home(), 2, 100, 300, sheet, room, 64)
near(p.z, 2, "twice") near(p.x, -100, "x") near(p.y, -300, "y")
local sx, sy = B.toSheet(p, 100, 300) near(sx, 100, "the point under the fingers stays") near(sy, 300, "and its height")
p = B.zoomAt(B.home(), 2, 100, 300, sheet, room, 64, 150, 340)
sx, sy = B.toSheet(p, 150, 340) near(sx, 100, "it goes with the fingers") near(sy, 300, "down too")
near(B.zoomAt(B.home(), 100, 0, 0, sheet, room, 64).z, 8, "largest") near(B.zoomAt(B.home(), 0.01, 0, 0, sheet, room, 64).z, 0.25, "smallest")

p = B.move(B.home(), 9999, 9999, sheet, room, 64) near(p.x, 336, "a strip stays in view at the right") near(p.y, 736, "and below")
p = B.move(B.home(), -9999, -9999, sheet, room, 64) near(p.x, -336, "left") near(p.y, -736, "above")
p = B.move({ z = 0.25, x = 0, y = 0 }, -9999, 0, { w = 100, h = 100 }, room, 64) near(p.x, 0, "a sheet smaller than that stays in view whole")

ok(B.isHome(B.settle({ z = 1.03, x = 10, y = -20 }, 24)), "nearly in its place: falls into it")
p = B.settle({ z = 0.98, x = 100, y = 0 }, 24) near(p.z, 1, "nearly 100 %") near(p.x, 100, "but elsewhere")
near(B.settle({ z = 1.3, x = 1, y = 1 }, 24).z, 1.3, "a zoom one chose stays")

-- Zooming there and back anywhere gives the same place, as long as no edge is in the way.
math.randomseed(3)
for _ = 1, 500 do
    local a = { z = math.random() * 2 + 1, x = -math.random(200), y = -math.random(200) }
    local fx, fy, z = math.random(400), math.random(800), math.random() * 2 + 1
    local b = B.zoomAt(B.zoomAt(a, z, fx, fy, sheet, room, -1e9), a.z, fx, fy, sheet, room, -1e9)
    if math.abs(b.x - a.x) > 1e-6 then
        local c = B.zoomAt(a, z, fx, fy, sheet, room, 64)
        ok(c.x >= 64 - sheet.w * z - 1e-6 and c.x <= 336 + 1e-6, "in view")
    else near(b.x, a.x, "back") end
end

for z = 0.25, 8, 0.13 do
    local l = B.lines(-37 * z, z, 1000, 24)
    ok(#l >= 2, "lines at " .. z)
    local step = l[2][1] - l[1][1]
    ok(step >= 23 and step <= 48, "distance of the lines " .. step .. " at " .. z)
    ok(l[1][1] >= 0 and l[#l][1] < 1000, "inside")
end
ok(B.lines(0, 1, 100, 24)[1][2], "the edge of the sheet is a strong line")
near(#B.lines(0, 1, 100, 24), 5, "0, 24, 48, 72, 96")

ok(B.percent(1.25) == "125%", "percent")
ok(B.flag{ order = 0 } == "z" and B.flag{ order = 3, factor = 1.5 } == "z3:1.500" and B.flag{ order = 4, factor = 0 } == "z4:0.000", "orders")
print("blueprinttest: " .. n .. " checks ok")
