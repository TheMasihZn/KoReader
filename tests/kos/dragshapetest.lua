-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit, from the repository root: tests/kos/dragshapetest.lua
local D = dofile("frontend/apps/kos/dragshape.lua")
local n = 0
local function check(c, m) n = n + 1; assert(c, m) end
local function R(x, y, w, h) return { x = x, y = y, w = w, h = h } end
local function inside(r, x, y) return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h end

-- what is uncovered: every pixel of the old place that the new one doesn't cover, once, and no other
local old = R(5, 5, 8, 6)
for x = -4, 16 do for y = -4, 14 do
    local new = R(x, y, 7, 5)
    local parts = D.exposed(old, new)
    check(#parts <= 4, "at most four")
    for px = 0, 24 do for py = 0, 20 do
        local hits = 0
        for _, p in ipairs(parts) do if inside(p, px, py) then hits = hits + 1 end end
        if hits ~= ((inside(old, px, py) and not inside(new, px, py)) and 1 or 0) then error("pixel " .. px .. "," .. py) end
    end end
end end

-- e-ink: every edge pixel, old and new, is refreshed; the middle of a large outline isn't
local a, b = R(100, 100, 400, 300), R(116, 100, 400, 300)
local up = D.edgeUpdates(a, b, 4)
for _, r in ipairs{ a, b } do for _, e in ipairs(D.edges(r, 4)) do
    for _, p in ipairs{ { e.x, e.y }, { e.x + e.w - 1, e.y + e.h - 1 } } do
        local hit = false
        for _, u in ipairs(up) do hit = hit or inside(u, p[1], p[2]) end
        check(hit, "edge refreshed")
    end
end end
local area = 0
for _, u in ipairs(up) do check(not inside(u, 300, 250), "middle stays clean") area = area + u.w * u.h end
check(area < 0.15 * 400 * 300, "few pixels: " .. area)
check(#D.edgeUpdates(R(0, 0, 100, 100), R(900, 900, 100, 100), 4) == 8, "a jump: old and new edges apart")

-- frames: only the newest place counts, and the touches that came in meanwhile get their turn first
check(D.wait(1000, nil, nil, 0, 2) == 0, "first frame at once")
check(D.wait(1000, 970, 1000, 0, 2) == 2, "after a slow frame, a short pause for touches")
check(D.wait(1010, 1000, 1001, 100, 2) == 90, "e-ink waits for the panel")
check(D.wait(1200, 1000, 1001, 100, 2) == 0, "late: at once")

check(not D.clip(R(-10, 0, 10, 10), 100, 100), "off the screen")
local c = D.clip(R(-5, 95, 20, 20), 100, 100)
check(c.x == 0 and c.y == 95 and c.w == 15 and c.h == 5, "cut")
check(D.message("window", R(1.7, 2, 3, 4), { { 9, 9 }, { 5.5, 6 } }, 2) == "window;1,2,3,4;5,6", "message")
check(D.message("window", nil, {}) == "none;;", "nothing to show")

-- the examples of functions/dragShape.function; WRITE=1 writes the answers instead of comparing them
package.path = "frontend/?.lua;" .. package.path
local decode = dofile("frontend/apps/kos/qstate.lua").decode
local function encode(v)
    if type(v) == "number" then return ("%g"):format(v) end
    if type(v) ~= "table" then return type(v) == "string" and '"' .. v .. '"' or v == nil and "null" or tostring(v) end
    local out = {}
    if v.x then return ('{"x":%g,"y":%g,"w":%g,"h":%g}'):format(v.x, v.y, v.w, v.h) end
    for i, x in ipairs(v) do out[i] = encode(x) end
    return "[" .. table.concat(out, ",") .. "]"
end
local base, answers = "functions/dragShape.function/dragShape", {}
for line in io.lines(base .. ".input") do
    local a = decode(line)
    answers[#answers + 1] = encode(D[a[1]](unpack(a, 2)))
end
if os.getenv("WRITE") then
    local f = io.open(base .. ".output", "w")
    f:write(table.concat(answers, "\n"), "\n")
    f:close()
end
local i = 0
for line in io.lines(base .. ".output") do i = i + 1 check(line == answers[i], "example " .. i .. ": " .. tostring(answers[i])) end
check(i == #answers, "as many answers as examples")
print("dragshapetest: " .. n .. " checks ok")
