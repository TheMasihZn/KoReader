-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- texlua or luajit, from the repository root: tests/kos/docktest.lua
local D = dofile("frontend/apps/kos/docklayout.lua")
local n = 0
local function check(c, m) n = n + 1; assert(c, m) end
local function apart(a, b)
    return a.w == 0 or a.h == 0 or b.w == 0 or b.h == 0
        or a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y
end
local screens = { { 904, 2316 }, { 1812, 2176 }, { 2176, 1812 }, { 1072, 1448 }, { 1920, 1080 }, { 300, 200 } }
local bools = { true, false }
for _, sc in ipairs(screens) do
    local area = { x = 0, y = 40, w = sc[1], h = sc[2] - 40 }
    for _, l in ipairs(bools) do for _, r in ipairs(bools) do for _, b in ipairs(bools) do
        for _, kb in ipairs{ false, "bottom", "left", "right" } do
            local o = D.solve(area, { stripe = 60, divider = 10, min = 280, sizes = {},
                stripes = { left = l or b, right = r }, open = { left = l, right = r, bottom = b },
                keyboard = kb and { side = kb } or nil })
            local all, sum = { o.center }, o.center.w * o.center.h
            local function add(x) all[#all + 1] = x; sum = sum + x.w * x.h end
            for _, x in pairs(o.stripes) do add(x) end
            for _, x in ipairs(o.dividers) do add(x.rect) end
            if o.keyboard then add(o.keyboard) end
            for _, d in pairs(o.docks) do if not d.overlay then add(d.rect) end end
            for i = 1, #all do for j = i + 1, #all do check(apart(all[i], all[j]), "overlap") end end
            check(sum == area.w * area.h, "every pixel once: " .. sum)
            check((o.docks.left ~= nil) == l and (o.docks.right ~= nil) == r and (o.docks.bottom ~= nil) == b, "open docks shown")
            if o.docks.left and o.docks.right then check(apart(o.docks.left.rect, o.docks.right.rect), "docks apart") end
            for _, d in pairs(o.docks) do
                check(d.rect.x >= 0 and d.rect.y >= 40 and d.rect.x + d.rect.w <= area.w and d.rect.y + d.rect.h <= 40 + area.h, "inside")
            end
        end
    end end end
end
-- wide: dock beside the centre; narrow: under it; no height either: drawer over it
local s = { stripe = 60, divider = 10, min = 400, open = { left = true }, stripes = { left = true } }
check(not D.solve({ x = 0, y = 0, w = 1812, h = 2176 }, s).docks.left.overlay, "beside")
local low = D.solve({ x = 0, y = 0, w = 800, h = 2316 }, s)
check(low.docks.left.low and apart(low.docks.left.rect, low.center) and low.dividers[1].key == "left_low", "under")
check(D.solve({ x = 0, y = 0, w = 800, h = 700 }, s).docks.left.overlay, "drawer")
-- edges, floats, resize
local a = { x = 0, y = 0, w = 1000, h = 800 }
check(D.edgeAt(a, { x = 5, y = 400 }, 30) == "left" and D.edgeAt(a, { x = 990, y = 400 }, 30) == "right")
check(D.edgeAt(a, { x = 500, y = 790 }, 30) == "bottom" and D.edgeAt(a, { x = 500, y = 5 }, 30) == "top")
check(D.edgeAt(a, { x = 500, y = 400 }, 30) == nil)
local want = { x = 900, y = 700, w = 400, h = 300 }
local f = D.fitFloat(a, want, 100)
check(f.x == 600 and f.y == 500 and want.x == 900, "pushed inside, wish kept")
local r = D.resize({ x = 100, y = 100, w = 300, h = 300 }, { l = true, b = true }, 500, 50, 120)
check(r.x == 280 and r.w == 120 and r.h == 350, "left edge stops at the minimum")
check(D.gripAt({ x = 0, y = 0, w = 100, h = 100 }, { x = 98, y = 98 }, 8, 20).b, "corner")
check(D.gripAt({ x = 0, y = 0, w = 100, h = 100 }, { x = 50, y = 50 }, 8, 20) == nil, "inside is the app's")
check(math.abs(D.sizeAt("right", a, 700) - 0.3) < 1e-9 and D.sizeAt("left", a, -50) == 0.1)
local back = D.fromShares(a, D.toShares(a, { x = 100, y = 80, w = 500, h = 400 }))
check(math.abs(back.x - 100) <= 1 and math.abs(back.w - 500) <= 1, "shares round trip")
for i = 0, 20 do local c = D.cascade(a, i, 40); check(c.x + c.w <= 1000 and c.y + c.h <= 800, "cascade inside") end
check(D.gripAt({ x = 50, y = 50, w = 100, h = 100 }, { x = 100, y = 45 }, 8, 20).t, "from just above")
-- the bar at the bottom of the windows: the same, the other way up
local w100 = { x = 0, y = 0, w = 100, h = 100 }
check(D.gripAt(w100, { x = 50, y = 94 }, 8, 20, true) == nil, "low: the bar moves the window")
check(D.gripAt(w100, { x = 50, y = 105 }, 8, 20, true).b and D.gripAt(w100, { x = 50, y = 5 }, 8, 20, true).t, "low: edges")
local lc, uc = D.gripAt(w100, { x = 95, y = 94 }, 8, 20, true), D.gripAt(w100, { x = 95, y = 10 }, 8, 20, true)
check(lc.r and lc.b and uc.r and uc.t, "low: corners")
check(D.gripAt(w100, { x = 50, y = 50 }, 8, 20, true) == nil and D.gripAt(w100, { x = 98, y = 50 }, 8, 20, true).r)
check(D.edgeAt(a, { x = 500, y = 780 }, 30, true) == nil and D.edgeAt(a, { x = 500, y = 795 }, 30, true) == "bottom")
for i = 0, 20 do
    local c, d = D.cascade(a, i, 40, true), D.cascade(a, i + 1, 40, true)
    check(c.x >= 0 and c.y >= 0 and c.x + c.w <= 1000 and c.y + c.h <= 800, "low cascade inside")
    check(d.y <= c.y - 39 or d.y > c.y, "low cascade leaves the bar below free")
end
for k = 1, 12 do
    local p = D.spread({ x = 0, y = 0, w = 1400, h = 900 }, k, 10, 150, 40)
    check(#p == k)
    for i = 1, k do for j = i + 1, k do check(apart(p[i], p[j]), "spread apart") end end
end
local z = D.scale({ x = 100, y = 100, w = 200, h = 100 }, 0.5, 10, 0, 20)
check(z.w == 100 and z.h == 50 and z.x == 160 and z.y == 125, "scaled around the middle")

-- windows are fermions: whatever they want, no two in the same place; the first keeps its own when all fit
do
    math.randomseed(7)
    local function over(a, b) return a.x < b.x + b.w - 0.01 and b.x < a.x + a.w - 0.01 and a.y < b.y + b.h - 0.01 and b.y < a.y + a.h - 0.01 end
    for _, a in ipairs{ { x = 0, y = 0, w = 720, h = 1600 }, { x = 40, y = 0, w = 1772, h = 1760 }, { x = 0, y = 0, w = 1400, h = 800 } } do
        for _ = 1, 300 do
            local wants = {}
            for i = 1, math.random(1, 7) do
                local w, h = math.random(200, a.w), math.random(200, a.h)
                wants[i] = { x = a.x + math.random(0, a.w - w), y = a.y + math.random(0, a.h - h), w = w, h = h }
            end
            local got = D.settle(a, wants, 2, 180, function(r) return r end)
            local small = D.settle(a, wants, 2, 260, nil, 200)
            for i = 1, #wants do
                check(small[i], "before one leaves, all get narrower")
                if small[i] then check(small[i].w >= 199 and small[i].h >= 199, "never below the least") for j = 1, i - 1 do check(not over(small[i], small[j]), "small ones side by side") end end
            end
            local free, seen = true, 0
            for i = 1, #wants do local r = got[i]
                if r then
                    seen = seen + 1
                    free = free and r.x >= a.x - 0.01 and r.y >= a.y - 0.01 and r.x + r.w <= a.x + a.w + 0.01 and r.y + r.h <= a.y + a.h + 0.01
                    for j = 1, i - 1 do free = free and not (got[j] and over(r, got[j])) end
                else free = free and i > 1 end
            end
            check(free, "no window on another, none outside")
            check(seen >= math.min(#wants, 2), "two are always seen")
            if #wants == 1 then check(got[1].x == wants[1].x and got[1].w == wants[1].w, "alone it is where it wants to be") end
        end
    end
end

print("docktest: " .. n .. " checks ok")
