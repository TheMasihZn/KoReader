-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/listenwindow_test.lua  (from KoReader's root)
package.path = "frontend/?.lua;" .. package.path
local L = require("apps/kos/listenwindow")
local checks, fails = 0, 0
local function check(ok, what) checks = checks + 1 if not ok then fails = fails + 1 print("FAIL " .. what) end end

local lines = { { text = "one" }, { text = "two" }, "three", { text = "  " }, { text = "four" } }
local v = L.view(lines, "and now I am say", 4)
check(v.live and v.word == "say" and v.before == "and now I am ", "while speaking: the last word is marked")
check(#v.past == 3 and v.past[1] == "two" and v.past[3] == "four", "three lines said before, oldest first, blanks left out")
v = L.view(lines, nil, 4)
check(not v.live and v.word == "" and v.before == "four", "silence: the last sentence below, unmarked")
check(#v.past == 3 and v.past[3] == "three", "and three before it")
v = L.view({}, "سلام", 4)
check(v.word == "سلام" and v.before == "", "one Persian word being said")
v = L.view({}, nil, 4)
check(v.before == "" and v.word == "" and #v.past == 0, "nothing said yet")
v = L.view(lines, "x", 1)
check(#v.past == 0, "one line: only the one being said")
check(L.tail("abcdef", 10) == "abcdef", "short line whole")
check(L.tail("abcdefghij", 5) == "…ghij", "long line: its end, the newest words")
check(L.tail("سلام دنیا", 4) == "…نیا", "characters, not bytes")
check(L.rtl("سلام دنیا") and L.rtl("…سلام") and L.rtl("2 سلام"), "Persian runs right to left")
check(not L.rtl("hello سلام") and not L.rtl("…hello") and not L.rtl(""), "English runs left to right")
print(string.format("listenwindow: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
