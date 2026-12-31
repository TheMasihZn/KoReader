-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Places of dialogs. Run: python3 tl.py tests/kos/dialogplacetest.lua, or any LuaJIT with frontend/ on package.path.
package.path = "frontend/?.lua;" .. package.path
local D = require("apps/kos/dialogplace")
local n = 0
local function is(a, b, what) n = n + 1 assert(a == b, what .. ": " .. tostring(a) .. " instead of " .. tostring(b)) end
-- a dialog of 400x200 normally in the middle of 1000x2000, moved to the lower right
local at = D.middle({ x = 500, y = 1500, w = 400, h = 200 }, 1000, 2000)
is(at.x, 0.7, "middle x") is(at.y, 0.8, "middle y")
local dx, dy = D.offset(at, 1000, 2000, 2000, 300, 900, 400, 200)
is(300 + dx, 500, "same place x") is(900 + dy, 1500, "same place y")
dx, dy = D.offset(at, 1000, 2000, 2000, 50, 500, 900, 1000)
is(50 + dx, 100, "larger one stays inside, x") is(500 + dy, 1000, "and y")
dx, dy = D.offset(at, 1000, 2000, 1200, 300, 900, 400, 200)
is(900 + dy, 1000, "above the keyboard")
dx, dy = D.offset(at, 2000, 1000, 1000, 0, 0, 400, 200)
is(dx, 1200, "turned: the same share of the screen") is(dy, 700, "y")
for w = 100, 3000, 700 do for x = 0, 1, 0.25 do
    dx = D.offset({ x = x, y = x }, 1000, 1000, 1000, 0, 0, w, w)
    n = n + 1 assert(dx >= 0 and (dx + w <= 1000 or dx == 0), "inside or at the top left")
end end
print("dialogplacetest: " .. n .. " checks ok")
