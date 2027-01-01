-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/bendkeys_test.lua   (from the repository's folder)
package.path = "frontend/?.lua;" .. package.path
local B, M = require("apps/kos/bendkeys"), require("apps/kos/ui/manifold")
local n, bad = 0, 0
local function check(ok, what) n = n + 1 if not ok then bad = bad + 1 print("FAIL " .. what) end end
local function near(a, b, e) return math.abs(a - b) <= (e or 0.01) end

-- a keyboard of 4 rows on a screen of 720 x 1600, the rows 10, 9, 7 and a wide space bar
local W, H, Q = 720, 1600, 72
local box, keys = { x = 0, y = 100, w = W, h = H - 100 }, {}
for r, count in ipairs{ 10, 9, 7 } do
    for i = 1, count do keys[#keys + 1] = { x = (W - count * Q) / 2 + (i - 1) * Q, y = H - (5 - r) * Q, w = Q, h = Q } end
end
keys[#keys + 1] = { x = 2 * Q, y = H - Q, w = 6 * Q, h = Q }
local function through(steps)
    local s, out = M.space(box, steps), {}
    for i, p in ipairs(B.points(keys)) do out[i] = { s:toScreen(p[1], p[2]) } end
    return out
end
local function apart(rects)
    for i = 1, #rects do for j = i + 1, #rects do
        local a, b = rects[i], rects[j]
        if a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h then return false end
    end end
    return true
end
local function inside(rects)
    for _, r in ipairs(rects) do if r.x < box.x or r.y < box.y or r.x + r.w > box.x + box.w or r.y + r.h > box.y + box.h then return false end end
    return true
end

local flat = B.place(keys, through{}, box)
local same = true
for i, r in ipairs(flat) do same = same and r.x == keys[i].x and r.y == keys[i].y and r.w == keys[i].w and r.h == keys[i].h and near(r.k, 1) end
check(same, "flat space: every key where it was, to the pixel")

-- the whole keyboard gets smaller where space can't bend on, and comes back first
local t, z = B.whole(1, 200, 100, 0.2) check(t == 1 and z == 1, "space bends first")
t, z = B.whole(1, 200, 50, 0.2, 2 / 3) check(t == 2 / 3 and near(z, 0.5), "then all of it gets smaller: " .. z)
t, z = B.whole(1, 200, 1, 0.2, 0.5) check(z == 0.2, "two fingers still fit on it")
t, z = B.whole(0.5, 100, 150, 0.2) check(t == 0 and near(z, 0.75), "opened: larger again, nothing bends")
t, z = B.whole(0.5, 100, 300, 0.2) check(z == 1 and near(100 + 200 * t, 150), "the rest of the way is a lens")
t, z = B.whole(0.5, 100, 80, 0.2) check(t == 0 and near(z, 0.4), "closed further")

-- a finger that rests: the pull gets wider and the stress smaller until it is as soft as it gets, the key stays under the finger
local R, stress, frames, first = 90, math.huge, 0, nil
while true do
    local space, P = M.space(box, {}), {}
    space:pull({ { 300, 1300 } }, { { 340, 1240 } }, R)
    for i, p in ipairs(B.points(keys)) do P[i] = { space:toScreen(p[1], p[2]) } end
    local now = B.stress(B.points(keys), P, #keys)
    if now >= stress then break end
    local x, y = space:toScreen(300, 1300)
    check(near(x, 340) and near(y, 1240), "the finger keeps its key")
    first, stress, frames, R = first or now, now, frames + 1, B.softer(R, 72, 1500)
end
check(frames > 5 and stress < first * 0.7, ("softer: %.3f to %.3f in %d frames, reach %.0f"):format(first, stress, frames, R))
print(("rest: stress %.3f to %.3f in %d frames, reach %.0f"):format(first, stress, frames, R))

math.randomseed(7)
local small, one = 1, 0
for case = 1, 60 do -- any pulls, one after another, also wild ones
    local s = M.space(box, {})
    for _ = 1, math.random(1, 4) do
        local from, to = {}, {}
        for f = 1, math.random(1, 2) do
            from[f] = { math.random(0, W), math.random(H - 400, H) }
            to[f] = { math.random(0, W), math.random(0, H) }
        end
        if from[2] and (from[1][1] - from[2][1]) ^ 2 + (from[1][2] - from[2][2]) ^ 2 < 2500 then from[2], to[2] = nil, nil end
        s:pull(from, to, math.random(24, 700))
    end
    local r = B.place(keys, through(s.steps), box)
    check(apart(r), "no key touches another " .. case) check(inside(r), "none leaves its room " .. case)
    for i, k in ipairs(r) do
        small = math.min(small, k.k) one = math.max(one, k.k)
        check(k.w <= keys[i].w and k.h <= keys[i].h, "never larger than on the flat page")
        local ratio = keys[i].w / keys[i].h
        check(near(k.w, k.h * ratio, 2 * ratio + 2), "never deformed, but for whole pixels")
    end
end
check(one <= 1 and small < 0.2, "sizes from " .. small .. " to " .. one)

-- the key under the finger goes with it exactly, two fingers hold two keys
local s = M.space(box, {})
local a, b = keys[14], keys[17]
local c = function(k) return { k.x + k.w / 2, k.y + k.h / 2 } end
s:pull({ c(a), c(b) }, { { 200, 900 }, { 600, 1000 } }, 90)
local r = B.place(keys, through(s.steps), box)
check(near(r[14].x + r[14].w / 2, 200, 1) and near(r[14].y + r[14].h / 2, 900, 1), "first finger") check(near(r[17].x + r[17].w / 2, 600, 1) and near(r[17].y + r[17].h / 2, 1000, 1), "second finger")

-- undo and flat
local bend = { steps = {}, pulls = {} }
local function pull(k) for _ = 1, k do bend.steps[#bend.steps + 1] = { 1 } end bend.pulls[#bend.pulls + 1] = k end
pull(3) pull(5)
B.undo(bend) check(#bend.steps == 3 and #bend.pulls == 1, "the last pull is gone")
B.flat(bend) check(#bend.steps == 0 and #bend.old.steps == 3, "flat")
B.flat(bend) check(#bend.old.steps == 3, "flat again keeps what can come back")
B.undo(bend) check(#bend.steps == 3 and #bend.pulls == 1 and not bend.old, "and it can be taken back")
B.undo(bend) B.undo(bend) check(#bend.steps == 0 and #bend.pulls == 0, "nothing more to undo")

-- one dot where four keys meet
local dots = B.dots(keys)
check(#dots == 8 + 6, "8 between the rows of 10 and 9, 6 between 9 and 7, none above the wide key: " .. #dots)
for _, d in ipairs(dots) do check((H - d[2]) % Q == 0, "between two rows") end
local four = B.dots{ { x = 0, y = 0, w = 10, h = 10 }, { x = 10, y = 0, w = 10, h = 10 }, { x = 0, y = 10, w = 10, h = 10 }, { x = 10, y = 10, w = 10, h = 10 } }
check(#four == 1 and four[1][1] == 10 and four[1][2] == 10, "four keys: one dot in their middle")
check(#B.dots{ { x = 0, y = 0, w = 10, h = 10 }, { x = 90, y = 0, w = 10, h = 10 }, { x = 0, y = 10, w = 10, h = 10 }, { x = 90, y = 10, w = 10, h = 10 } } == 0, "none in an empty middle")

-- a touch beside a small key
local i, d = B.nearest({ { x = 0, y = 0, w = 10, h = 10 }, { x = 40, y = 0, w = 10, h = 10 } }, 32, 5, 24)
check(i == 2 and d == 8, "the nearer one") check(B.nearest({ { x = 0, y = 0, w = 10, h = 10 } }, 60, 5, 24) == nil, "too far")
i, d = B.nearest({ { x = 0, y = 0, w = 10, h = 10 } }, 5, 5, 24) check(i == 1 and d == 0, "on it")

print(n .. " checks, " .. bad .. " failures")
os.exit(bad == 0 and 0 or 1)
