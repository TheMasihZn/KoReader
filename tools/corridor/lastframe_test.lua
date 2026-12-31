-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Last pictures of programs (apps/kos/lastframe.lua) and the smooth wallpaper (winwall.lua): run by tools/corridor/test.lua
return function(check)
    local LastFrame = require("apps/kos/lastframe")
    for _, c in ipairs{ { 480, 576, 100, 100, 100, 120 }, { 480, 200, 100, 100, 240, 100 }, { 50, 50, 100, 80, 100, 100 }, { 481, 577, 97, 97, 97, 116 } } do
        local _, w, h = LastFrame.cover(c[1], c[2], c[3], c[4])
        check(w == c[5] and h == c[6], ("%dx%d covers %dx%d: %dx%d"):format(c[1], c[2], c[3], c[4], w, h))
    end
    local before = math.huge
    for i = 0, 11 do
        local inset, share = LastFrame.inset(12, i)
        check(inset <= before and inset <= 12 and share >= 0 and share < 1, "a corner gets wider from row to row: " .. i)
        before = inset
    end
    check(LastFrame.inset(12, 12) == 0, "below the corner the row is full")

    local Wall = require("apps/kos/winwall")
    local sum = 0
    for i = 0, 999 do sum = sum + Wall.level(100.3, (i + 0.5) / 1000) end
    check(math.abs(sum / 1000 - 100.3) < 0.002, "noise keeps the value between two levels: " .. sum / 1000)
    check(Wall.level(100, 0) == 100 and Wall.level(100, 0.999) == 100, "a whole level stays as it is")
    check(Wall.level(255, 0.999) == 255 and Wall.level(-0.4, 0) == 0, "never outside 0 to 255")
end
