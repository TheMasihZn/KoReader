-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/flowaround_test.lua
package.path = "frontend/?.lua;" .. package.path
local F = require("apps/kos/flowaround")
local O = require("apps/kos/overlap")
local n, bad = 0, 0
local function ok(c, what) n = n + 1 if not c then bad = bad + 1 print("FAIL " .. what) end end
math.randomseed(3)
for round = 1, 200 do
    local area = { x = 10, y = 20, w = 900, h = 1200 }
    local shapes = {}
    for i = 1, round % 4 do
        shapes[i] = { x = math.random(0, 700), y = math.random(0, 900), w = math.random(50, 500), h = math.random(50, 400) }
    end
    local words = {}
    for i = 1, 300 do words[i] = math.random(30) == 1 and "\n" or math.random(10, 120) end
    for _, rtl in ipairs{ false, true } do
        local placed, rest = F.text(area, 30, shapes, words, { space = 8, min_w = 60, rtl = rtl })
        local clear, order, apart, last_y = true, true, true, 0
        for k, p in ipairs(placed) do
            local r = { x = p[2], y = p[3], w = words[p[1]], h = 30 }
            for _, s in ipairs(shapes) do if O.touch(r, s) then clear = false end end
            if p[2] < area.x or p[2] + r.w > area.x + area.w then clear = false end
            if p[3] < last_y then order = false end
            last_y = p[3]
            local q = placed[k - 1]
            if q and O.touch(r, { x = q[2], y = q[3], w = words[q[1]], h = 30 }) then apart = false end
        end
        ok(clear, "no word under a shape or outside") ok(order, "reading order") ok(apart, "words apart")
        local real = 0
        for i = 1, (rest or #words + 1) - 1 do if words[i] ~= "\n" then real = real + 1 end end
        ok(real == #placed, "every word before the first one left out is placed")
    end
    local cells = F.grid(area, 88, 92, shapes, 60)
    local clear = true
    for _, c in ipairs(cells) do for _, s in ipairs(shapes) do
        if O.touch({ x = c[1], y = c[2], w = 88, h = 92 }, s) then clear = false end
    end end
    ok(clear, "no cell under a shape")
end
-- a word wider than the page still appears, once
local p, rest = F.text({ x = 0, y = 0, w = 100, h = 90 }, 30, {}, { 400, 20 }, {})
ok(#p == 2 and not rest, "too wide a word stands alone")
p, rest = F.text({ x = 0, y = 0, w = 100, h = 60 }, 30, { { x = 0, y = 0, w = 100, h = 60 } }, { 20 }, {})
ok(#p == 0 and rest == 1, "no room at all")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
