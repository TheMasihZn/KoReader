-- The quantum: whole steps, whole pixels, whole rows.   luajit tools/corridor/quantum_test.lua
package.path = "frontend/?.lua;" .. package.path
local Q = require("apps/kos/ui/quantum")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
for step = 1, 24 do
    check(Q.dp(40, step) == Q.STEPS * step, "40 dp is one quantum at " .. step)
    for dp = -700, 700 do
        local px = Q.dp(dp, step)
        check(px == math.floor(px), "a whole pixel: " .. dp)
        check((dp == 0) == (px == 0), "nothing only for 0: " .. dp)
        check(px == -Q.dp(-dp, step), "the same to both sides: " .. dp)
        if math.abs(dp) > Q.LINE then check(px % step == 0, "whole steps: " .. dp) end
        check(px >= Q.dp(dp - 1, step), "never smaller for more: " .. dp)
    end
end
local before = 1e9
for step = 1, 24 do -- a smaller scale has more rows, and what is left is less than one
    local rows, left = Q.fit(2000, step)
    check(rows <= before and rows * Q.STEPS * step + left == 2000 and left < Q.STEPS * step, "rows at " .. step)
    before = rows
end
for width = 240, 2400, 7 do for tenth = 10, 200 do
    local step = tenth / 10
    local got = Q.whole(step, width)
    check(got == math.floor(got) and got >= 1 and (got >= 0.9 * step or got == math.floor(step + 0.5)) and got <= step + 0.5, "at most a tenth smaller: " .. step .. " at " .. width)
    check(math.floor(width / (20 * got)) >= math.floor(width / (20 * math.floor(step + 0.5))), "never fewer columns: " .. step .. " at " .. width)
end end
check(Q.whole(12.08, 904) == 11, "a folded phone: four programs side by side")
check(Q.fit(2000, 4) == 2 * Q.fit(2000, 8), "half the scale, twice the rows")
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
