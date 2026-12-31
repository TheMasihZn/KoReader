-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/fit_test.lua: how large a window is (apps/kos/ui/fit.lua), without a screen.
package.path = "frontend/?.lua;" .. package.path
local Fit = dofile("frontend/apps/kos/ui/fit.lua")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL", what) end end
local function inside(p, a, gap) return p.x >= a.x + gap and p.y >= a.y + gap and p.x + p.w <= a.x + a.w - gap and p.y + p.h <= a.y + a.h - gap end

for _, size in ipairs{ { 904, 2197 }, { 1812, 2000 }, { 1400, 900 }, { 320, 400 } } do
    local area = { x = 0, y = 0, w = size[1], h = size[2] }
    local name = size[1] .. "x" .. size[2] .. " "
    for _, share in ipairs{ 0.05, 0.3, 0.6, 0.8 } do
        for windows = 0, 40 do
            local h = math.floor(area.h * share)
            local p = Fit.place(area, { w = 200, h = h }, { gap = 8, min_w = 250, n = windows, step = 36 })
            check(p and p.h == h, name .. "as high as its content")
            check(p and p.w == 250, name .. "never narrower than asked")
            check(p and inside(p, area, 8), name .. "inside the screen, window " .. windows .. " of " .. share)
            check(p and math.abs((p.x - area.x) - (area.w - p.x - p.w)) <= 1, name .. "the same distance left and right")
        end
        local first = Fit.place(area, { w = 200, h = area.h * share }, { gap = 8 })
        check(area.h - first.y - first.h == 8, name .. "at the bottom, with the same distance as elsewhere")
    end
    check(Fit.place(area, { h = area.h * 0.81 }) == nil, name .. "what fills the screen gets all of it")
    check(Fit.place(area, { w = 9999, h = 50 }, { gap = 8 }).w == area.w - 16, name .. "never wider than the screen")
    check(Fit.place(area, { h = 50 }, { gap = 8, max_w = 300 }).w == 300, name .. "no wider than useful")
end
local area = { x = 0, y = 0, w = 900, h = 2000 }
local was = { x = 100, y = 1500, w = 700, h = 492 }
local more = Fit.again(area, was, { h = 800 })
check(more.y + more.h == 1992 and more.x == 100 and more.w == 700 and more.h == 800, "it grows upwards, its lower edge stays")
local less = Fit.again(area, more, { h = 492 })
check(less.y == was.y and less.h == was.h, "and comes back to where it was")
check(Fit.again(area, was, { h = 9000 }).h == 2000, "never higher than the screen")
check(Fit.again(area, was, { h = 9000 }).y == 0, "nor beyond its upper edge")
check(#Fit.widths(area, 8, 500) == 2 and Fit.widths(area, 8, 500)[1] == 500 and Fit.widths(area, 8, 500)[2] == 884, "the narrow width is tried first")
check(#Fit.widths(area, 8, 5000) == 1, "one width when the screen is narrow")
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
