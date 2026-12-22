-- luajit, from the repository root: tests/kos/nativewindowtest.lua
package.path = "frontend/?.lua;" .. package.path
local N = dofile("frontend/apps/kos/nativewindow.lua")
local D = dofile("frontend/apps/kos/docklayout.lua")
local function R(x, y, w, h) return { x = x, y = y, w = w, h = h } end
local n = 0
local function eq(a, b, what) n = n + 1 assert(a == b, what .. "\n got " .. tostring(a) .. "\nwant " .. tostring(b)) end

eq(N.plan{ { id = "a", rect = R(10, 20, 300, 400), touch = true, focus = true } }, "a;10,20,300,400;tf;100;10,20,300,400", "alone")
eq(N.plan{ { id = "a", rect = R(0, 0, 100, 100), covers = { R(50, 50, 100, 100) }, touch = true, opacity = 0.7 } },
    "a;0,0,100,100;t;70;0,0,100,50|0,50,50,50", "a corner is covered")
eq(N.plan{ { id = "a", rect = R(0, 0, 100, 100), covers = { R(0, 0, 60, 100), R(50, 0, 50, 100) } } }, "", "two windows cover it together")
eq(N.plan{ { id = "a", rect = R(0, 0, 100, 100), covers = { R(100, 0, 50, 50) } } }, "a;0,0,100,100;;100;0,0,100,100", "a neighbour covers nothing")

-- Against counting pixels: the parts are exactly what is left, and don't overlap.
math.randomseed(7)
for case = 1, 300 do
    local function any(m) return R(math.random(0, m), math.random(0, m), math.random(0, m), math.random(0, m)) end
    local r, covers = any(16), {}
    for i = 1, math.random(0, 5) do covers[i] = any(16) end
    local function inside(b, x, y) return x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h end
    local parts = D.visible(r, covers)
    for x = 0, 33 do for y = 0, 33 do
        local want, got = inside(r, x, y) and 1 or 0, 0
        for _, c in ipairs(covers) do if inside(c, x, y) then want = 0 end end
        for _, p in ipairs(parts) do if inside(p, x, y) then got = got + 1 end end
        assert(want == got, "case " .. case .. " at " .. x .. "," .. y)
    end end
    n = n + 1
end

local e = N.parseEvents("a.1\tfocus\t\nb.2\tfailed\tno such screen\nrubbish\n")
eq(#e, 2, "events") eq(e[1].id .. e[1].name .. e[1].text, "a.1focus", "event") eq(e[2].text, "no such screen", "text")
eq(#N.parseEvents(nil), 0, "nothing")
print("nativewindowtest: " .. n .. " checks ok")
