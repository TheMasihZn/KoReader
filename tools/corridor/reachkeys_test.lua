-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/reachkeys_test.lua   (from the repository root)
package.path = "frontend/?.lua;" .. package.path
local R = dofile("frontend/apps/kos/reachkeys.lua")
local checks, fails = 0, 0
local function check(ok, what) checks = checks + 1; if not ok then fails = fails + 1; print("FAIL " .. what) end end

local function keyset()
    local keys = {
        { id = " ", group = "essential", rank = 1 }, { id = "⌫", group = "essential", rank = 2 },
        { id = "⏎", group = "essential", rank = 3 }, { id = "⇧", group = "essential", rank = 4 },
        { id = "⌥", group = "essential", rank = 5 },
    }
    for c in ("qwertyuiopasdfghjklzxcvbnm"):gmatch(".") do keys[#keys + 1] = { id = c, group = "letter" } end
    keys[#keys + 1] = { id = "←", group = "other", rank = 9 }
    keys[#keys + 1] = { id = "→", group = "other", rank = 9 }
    keys[#keys + 1] = { id = "🌐", group = "other", rank = 5 }
    return keys
end
local function byId(plan) local t = {} for _, k in ipairs(plan.keys) do t[k.id] = k end return t end
local function overlap(a, b) return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h end

-- inside
check(R.inside({ kind = "circle", cx = 0, cy = 0, r = 10 }, 6, 8), "circle edge in")
check(not R.inside({ kind = "circle", cx = 0, cy = 0, r = 10 }, 8, 8), "circle corner out")
local tri = { kind = "polygon", points = { { 0, 0 }, { 100, 0 }, { 0, 100 } } }
check(R.inside(tri, 10, 10) and not R.inside(tri, 80, 80), "triangle")
check(R.minPx(360) == 100, "7 mm at 360 dpi is 100 px")

-- a wide rectangle: everything fits, nothing smaller than the minimum, nothing overlaps, all inside
local area = { kind = "rect", x = 0, y = 1500, w = 900, h = 500 }
local p = R.plan(area, keyset(), { min_px = 70, gap = 4 })
check(#p.keys == 34 and #p.dropped == 0, "all 34 keys placed")
check(p.size >= 70, "keys not below the minimum")
local ok_ov, ok_in = true, true
for i, a in ipairs(p.keys) do
    if not (R.inside(area, a.x, a.y) and R.inside(area, a.x + a.w, a.y + a.h)) then ok_in = false end
    for j = i + 1, #p.keys do if overlap(a, p.keys[j]) then ok_ov = false end end
end
check(ok_ov, "no keys overlap")
check(ok_in, "every key inside the area")
-- letters keep the layout's order in reading order
local t = byId(p)
local function before(a, b) return t[a].y < t[b].y or (t[a].y == t[b].y and t[a].x < t[b].x) end
check(before("q", "w") and before("w", "e") and before("p", "a") and before("l", "z"), "letters in layout order")
-- the essential keys are nearest the thumb
local anchor = { x = 450, y = 1750 }
local function d(k) return (k.x + k.w / 2 - anchor.x) ^ 2 + (k.y + k.h / 2 - anchor.y) ^ 2 end
check(d(t[" "]) <= d(t["←"]) and d(t["⌫"]) <= d(t["→"]), "essential keys nearer than arrows")

-- a small circle: not room for all at a pressable size: arrows go first, a "more" key appears
local small = { kind = "circle", cx = 800, cy = 1900, r = 330 }
p = R.plan(small, keyset(), { min_px = 100, gap = 4 })
t = byId(p)
check(p.size == 100, "smallest pressable size when it is tight")
check(#p.dropped > 0 and t.more ~= nil, "the rest behind a more key")
local dropped = table.concat(p.dropped, " ")
check(dropped:find("←", 1, true) and dropped:find("→", 1, true), "arrows dropped first")
check(t[" "] and t["⌫"] and t["⏎"], "essential keys kept")

-- a tall narrow area (taller than wide, unlike every keyboard)
local tall = { kind = "rect", x = 700, y = 600, w = 210, h = 1500 }
p = R.plan(tall, keyset(), { min_px = 60 })
check(#p.keys == 34 and p.size >= 60, "tall area takes all keys")

-- spare room: the space bar grows
p = R.plan({ kind = "rect", x = 0, y = 0, w = 1400, h = 400 }, keyset(), { min_px = 60, max_px = 100 })
t = byId(p)
check(p.size == 100 and t[" "].w > 100, "space bar grows into spare cells")

-- counted from the hand's corner: the same squares on every page, all with the same distance, none touching the edge
for _, size in ipairs{ { 904, 2197 }, { 1812, 2000 }, { 1400, 900 } } do
    local w, h, gap = size[1] - 6, size[2] - 6, 6
    local r = math.min(w * 0.95, h * 0.45)
    local area = { kind = "polygon", points = { { w, h } }, from_right = true, from_bottom = true }
    for i = 0, 12 do
        local a = math.pi + i / 12 * (math.pi / 2)
        area.points[#area.points + 1] = { w + r * math.cos(a), h + r * math.sin(a) }
    end
    local all = keyset()
    local few = {}
    for i = 1, 12 do few[i] = all[i] end
    local a = R.plan(area, all, { min_px = 30, gap = gap, count = #all })
    local b = R.plan(area, few, { min_px = 30, gap = gap, count = #all })
    check(a.size == b.size and a.box.x == b.box.x and a.box.y == b.box.y and a.box.w == b.box.w and a.box.h == b.box.h, "the same squares on both pages")
    check(a.box.y + a.box.h == h and a.box.x + a.box.w <= w, "they end at the hand's corner")
    local apart = true
    for _, k in ipairs(a.keys) do
        for _, m in ipairs(a.keys) do
            if k ~= m and k.y == m.y and m.x > k.x and m.x - k.x - k.w < gap then apart = false end
            if (h - k.y - k.h) % (a.size + gap) ~= 0 then apart = false end
        end
    end
    check(apart and #a.dropped == 0, "equal rows, no distance under the gap, no key left out")
end

for _, right in ipairs{ true, false } do -- pages: the key that turns them and the essential ones never move, every key is on one, the rest lies by the hand
    local area = { kind = "rect", x = 0, y = 0, w = 300, h = 400, from_right = right, from_bottom = true }
    local all, seen, first = {}, {}, {}
    for i = 1, 5 do all[i] = { id = "e" .. i, group = "essential", rank = i } end
    for i = 1, 30 do all[#all + 1] = { id = "l" .. i, group = "letter" } end
    for i = 1, 20 do all[#all + 1] = { id = "o" .. i, group = "other", rank = 8 } end
    local same, pages, low = true, 1, 0
    local page = 1
    while page <= pages do
        local p = R.plan(area, all, { min_px = 50, page = page })
        pages = p.pages
        local sum, n = 0, 0
        for _, k in ipairs(p.keys) do
            if k.id == "more" or k.id:sub(1, 1) == "e" then
                first[k.id] = first[k.id] or k
                if first[k.id].x ~= k.x or first[k.id].y ~= k.y then same = false end
            else
                check(not seen[k.id], "on one page only: " .. k.id)
                seen[k.id] = true
                sum, n = sum + k.y, n + 1
            end
        end
        if page == pages then low = sum / n end
        page = page + 1
    end
    local n = 0
    for _ in pairs(seen) do n = n + 1 end
    check(pages == 2 and same and first.more ~= nil, "two pages, the same keys in the same places")
    check(n == 50, "every key is on a page: " .. n)
    check(low > 200, "the last page lies low: " .. low)
end

print(string.format("reachkeys: %d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
