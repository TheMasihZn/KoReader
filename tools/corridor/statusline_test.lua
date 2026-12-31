-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--- The pure part of apps/kos/statusline.lua. Run: luajit tools/corridor/statusline_test.lua
package.path = "frontend/?.lua;" .. package.path
local S = require("apps/kos/statusline")
local n, bad = 0, 0
local function check(ok, what) n = n + 1 if not ok then bad = bad + 1 print("FAIL " .. what) end end

for w = 200, 2000, 97 do for h = 16, 130, 3 do for _i, wide in ipairs{ true, false } do for _j, left in ipairs{ true, false } do
    local a, b = S.place(w, h, wide, left)
    check(a.w * a.h + b.w * b.h == w * h, "the two places fill the row")
    check(a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y, "they never overlap")
    if wide then check((b.x == 0) == left, "ALM on the side of the hand") else check(b.y > a.y, "ALM below, next to the bar") end
end end end end
check(S.oneLine(" a\n\n b  c\n") == "a b c", "one line")
local function fits(limit) return function(t) return #t <= limit end end
check(S.tail("one two three", fits(20)) == "one two three", "fits as it is")
check(S.tail("one two three", fits(9)) == "…three", "the newest words stay")
check(S.tail("incomprehensible", fits(3)) == "…incomprehensible" or S.tail("incomprehensible", fits(3)) == "incomprehensible", "one long word is not taken apart")
check(S.rtl("سلام Q") and S.rtl("12: سلام") and not S.rtl("Q سلام") and not S.rtl("12") and not S.rtl("…"), "direction of the first letter")
print(n .. " checks, " .. bad .. " failed")
if bad > 0 then os.exit(1) end
