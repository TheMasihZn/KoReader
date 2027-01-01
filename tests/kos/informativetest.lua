-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Is a tap where the one before it was? From the repository root: luajit tests/kos/informativetest.lua
package.path = "frontend/?.lua;" .. package.path
local same = require("apps/kos/informative").same
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL", what) end end
local function at(ges, x, y, area) return { ges = ges, x = x, y = y, area = area } end
check(same(at("tap", 10, 10), at("tap", 14, 6), 5), "near")
check(not same(at("tap", 10, 10), at("tap", 16, 10), 5), "too far")
check(not same(at("hold", 10, 10), at("tap", 10, 10), 5), "a hold is not a tap")
check(not same(nil, at("tap", 10, 10), 5), "nobody touched")
check(same(at("tap", 10, 10, { x = 0, y = 0, w = 100, h = 20 }), at("tap", 99, 19), 5), "the same button")
check(not same(at("tap", 10, 10, { x = 0, y = 0, w = 100, h = 20 }), at("tap", 10, 20), 50), "beside the button")
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
