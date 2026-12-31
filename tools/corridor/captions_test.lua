-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- tools/corridor/captions_test.lua: what was said, on every page (apps/kos/captions.lua)
package.path = "frontend/?.lua;" .. package.path
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1 print("FAIL " .. what) end
end
local C = require("apps/kos/captions")

check(C.text(nil) == nil and C.text({ lines = {} }) == nil, "nothing said: no card")
check(C.text({ lines = { { text = "hello" } } }) == "hello", "the last sentence")
check(C.text({ lines = { { text = "a" }, { text = "b" } } }) == "b", "only the newest")
check(C.text({ lines = {}, interim = "سلام دنیا" }) == "سلام دنیا", "words being said")
check(C.text({ lines = {}, interim = "… ✎" }) == nil, "'listening' marks are no words")
check(C.text({ lines = { { text = "done" } }, interim = "next" }) == "done\nnext", "both: sentence above, words below")
local long = string.rep("word ", 60)
local t = C.text({ lines = { { text = long } } }, 50)
check(t:sub(1, 3) == "…" and #t <= 60, "long: its end, from a word")
check(C.tail("short", 10) == "short", "short stays")
local r = C.place(1000, 1800, 400, 100, 20)
check(r.x == 300 and r.y == 1680 and r.w == 400, "centred above the limit")
check(C.place(1000, 50, 400, 100, 20).y == 0, "kept on screen")
check(C.signature({ lines = { { text = "x" } } }) ~= C.signature({ lines = { { text = "x" } }, interim = "y" }), "signature sees new words")

print(string.format("captions: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
