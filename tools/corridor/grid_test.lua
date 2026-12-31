-- luajit tools/corridor/grid_test.lua   the grid every part of UniOS stands on (frontend/apps/kos/ui/grid.lua), the pure part
local function run(check)
    package.path = "frontend/?.lua;" .. package.path
    local Quantum = { rows = function(n) return 50 * n end, padding = function() return 1 end, px = function() return 5 end }
    local had, own = package.loaded["apps/kos/ui/quantum"], package.loaded["apps/kos/ui/grid"]
    package.loaded["apps/kos/ui/quantum"] = Quantum
    local Grid = dofile("frontend/apps/kos/ui/grid.lua")
    package.loaded["apps/kos/ui/quantum"], package.loaded["apps/kos/ui/grid"] = had, own

    check(Grid.down(149) == 100 and Grid.up(101) == 150 and Grid.near(124) == 100 and Grid.near(125) == 150 and Grid.inset() == 10, "lines before, after and nearest")
    check(Grid.down(150) == 150 and Grid.up(150) == 150, "a line is its own neighbour")
    local ok = true
    for w = 60, 900, 37 do for x = -40, 700, 23 do -- a window lies on the lines and never leaves the screen
        local r = Grid.rect({ x = x, y = x, w = w, h = w }, 720, 1700)
        ok = ok and r.x % 50 == 0 and r.y % 50 == 0 and r.w % 50 == 0 and r.h % 50 == 0 and r.x >= 0 and r.y >= 0 and r.x + r.w <= 720 and r.y + r.h <= 1700
        local at = Grid.stand(x, w, 2, 720)
        ok = ok and (at + 2) % 50 == 0
    end end
    check(ok, "windows stand on the lines")
    ok = true
    local y = 0
    for _, h in ipairs{ 43, 2, 50, 51, 120, 7, 30 } do
        local at, stop = Grid.row(y, h)
        ok = ok and at >= y and stop % 50 == 0 and (h <= 6 or at + h <= stop + 7)
        y = stop
    end
    check(ok and y == 400, "rows are whole cells high, a thin line takes no room: " .. y)
    check(Grid.content(200, 700) == 230 and Grid.content(900, 700) == 680, "the width between the two insets")

    -- lines: only where two points stand, from the first to the last of them
    local lines = Grid.lines{ { 25, 25 }, { 75.4, 24.8 }, { 25, 125 }, { 300, 300 } }
    local u, v = 0, 0
    for _, l in ipairs(lines) do
        if l[1] == "u" then u = u + 1 check(l[2] == 25 and l[3] == 25 and l[4] == 125, "the upright line") else v = v + 1 check(l[2] == 24 and l[3] == 25 and l[4] == 75.4, "the lying line") end
    end
    check(u == 1 and v == 1, "one line each, none for a point alone")
    check(#Grid.lines{ { 25, 25 }, { 25, 25.5 } } == 0, "the same point twice is no line")

    -- one dot where four cells meet
    local dots = Grid.dots{ { 25, 25 }, { 75, 25 }, { 125, 25 }, { 25, 75 }, { 75, 75 }, { 125, 75 } }
    check(#dots == 2 and dots[1][1] == 50 and dots[1][2] == 50 and dots[2][1] == 100, "six things: two dots")
    check(#Grid.dots{ { 25, 25 }, { 75, 25 }, { 75, 75 } } == 1 and #Grid.dots{ { 25, 25 }, { 75, 75 } } == 0, "one of the four may be empty, not two")
    dots = Grid.dots{ { 25, 25 }, { 75, 25 }, { 125, 25 }, { 40, 225 }, { 25, 75 }, { 75, 75 }, { 90, 300 } }
    check(#dots == 2 and dots[1][1] == 50 and dots[2][1] == 100, "what stands elsewhere does not move them")
    check(#Grid.dots{ { 25, 25 }, { 75, 25 }, { 25, 500 }, { 75, 500 } } == 0, "nor are far things neighbours")
    check(#Grid.dots{ { 25, 25 }, { 75, 25 }, { 125, 25 } } == 0, "a row alone has none")
    check(#Grid.apart({ { 0, 0 }, { 5, 0 }, { 12, 0 }, { 13, 3 } }, 10) == 2, "one that comes too near is not seen")

    -- the circle around the hand: a dot in the middle between each two controls on it
    local always, arc, held = Grid.always
    Grid.always = function(_id, at, stands) arc, held = at, stands end
    local on = {}
    for i = 0, 3 do on[i + 1] = { 600 - 200 * math.cos(i * math.pi / 6), 900 - 200 * math.sin(i * math.pi / 6) } end
    Grid.circle("hand", 600, 900, 200, on)
    ok = arc and #arc == 3 and #held == 4
    for i, d in ipairs(arc) do
        local a = (3 - i + 0.5) * math.pi / 6
        ok = ok and math.abs(d[1] - 600 + 200 * math.cos(a)) < 1e-6 and math.abs(d[2] - 900 + 200 * math.sin(a)) < 1e-6
    end
    check(ok, "the dots lie on the circle, between its controls")
    Grid.circle("hand", 600, 900, 200, { on[1] })
    check(arc == nil, "one control has no dot")
    Grid.always = always

    -- on a bent page a thing is as much smaller as the quantum at its place
    local M = require("apps/kos/ui/manifold")
    local map = M.soft({ { x = 200, y = 700, w = 300, h = 300 } }, { x = 0, y = 0, w = 720, h = 1700 })
    local x, y, size = Grid.seat(map, 360, 640, 30)
    check(size < 30 and size == 30 * M.scale(map, 360, 640, 30) and y ~= 640, "the size follows the quantum: " .. tostring(size))
    local _, _, same = Grid.seat(nil, 360, 640, 30)
    check(same == 30, "on a flat page nothing changes")
end
if arg and arg[0] and arg[0]:find("grid_test", 1, true) then
    local bad, n = 0, 0
    run(function(ok, msg) n = n + 1 if not ok then bad = bad + 1 print("FAIL: " .. msg) end end)
    print(("%d checks, %d failed"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
return run
