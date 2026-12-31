-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/overlap_test.lua
package.path = "frontend/?.lua;" .. package.path
local O = require("apps/kos/overlap")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL " .. what) end end
math.randomseed(5)
local area = { x = 0, y = 0, w = 1000, h = 1400 }
local bars = { { x = 0, y = 0, w = 1000, h = 60 }, { x = 0, y = 1300, w = 1000, h = 100 } }
local hidden, shown = 0, 0
for _ = 1, 300 do
    local items = {}
    for i = 1, math.random(1, 8) do
        local w, h = math.random(100, 700), math.random(100, 700)
        local pr = math.random(-3, 4)
        items[i] = { id = i, x = math.random(0, 900), y = math.random(0, 1300), w = w, h = h, min_w = 100, min_h = 80,
            priority = pr == -3 and -math.huge or pr }
    end
    local placed, out = O.solve(items, area, bars)
    ok(#placed + #out == #items, "every item is either placed or named as left out")
    local clear, inside, untouched, order = true, true, true, true
    for i, a in ipairs(placed) do
        if a.priority >= 1 then
            shown = shown + 1
            for j, b in ipairs(placed) do if i ~= j and b.priority >= 1 and O.touch(a, b) then clear = false end end
            for _, b in ipairs(bars) do if O.touch(a, b) then clear = false end end
            if a.x < 0 or a.y < 0 or a.x + a.w > 1000 or a.y + a.h > 1400 then inside = false end
        else
            local want = items[a.id]
            if a.x ~= want.x or a.w ~= want.w then untouched = false end
        end
        if i > 1 and placed[i - 1].priority > a.priority then order = false end
    end
    hidden = hidden + #out
    ok(clear, "1 and more never overlap") ok(inside, "on the screen") ok(untouched, "0 and below stay") ok(order, "back to front")
end
local p = O.solve({ { id = "a", x = 100, y = 100, w = 200, h = 200, priority = 1 }, { id = "b", x = 280, y = 100, w = 200, h = 200, priority = 2 } }, area)
ok(p[1].x == 100 and p[2].x == 300 and p[2].y == 100, "the second moves the shortest way")
p = O.solve({ { id = "a", x = 0, y = 0, w = 1000, h = 1000, priority = 1 }, { id = "b", x = 0, y = 0, w = 800, h = 800, min_w = 200, min_h = 200, priority = 2 } }, area)
ok(p[2].h <= 400 and p[2].h > 390, "shrinks no more than needed")
local _, out = O.solve({ { id = "a", x = 0, y = 0, w = 1000, h = 1400, priority = 1 }, { id = "b", x = 0, y = 0, w = 10, h = 10, priority = 2 } }, area)
ok(out[1] == "b", "no room: left out, not laid over")
print(string.format("%d checks, %d failed (%d shown, %d left out)", n, bad, shown, hidden))
os.exit(bad == 0 and 0 or 1)
