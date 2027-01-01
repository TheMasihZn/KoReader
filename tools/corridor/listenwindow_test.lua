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

-- scrolled by voice
for text, want in pairs{ ["Up."] = 3, ["Scroll down!"] = -3, ["up two lines"] = 2, ["Up, up, up."] = 9, ["go down a bit"] = -1, ["a line up"] = 1,
    ["Go to the top"] = math.huge, ["scroll to the end."] = -math.huge, ["go up to the top"] = math.huge, ["بالا"] = 3, ["برو پایین."] = -3,
    ["یه خط برو بالا"] = 1, ["دو خط پایین"] = -2, ["۵ خط بالا"] = 5, ["پایین‌تر"] = -3, ["برو اول"] = math.huge, ["برو آخر"] = -math.huge,
    ["nach oben"] = 3, ["runter"] = -3, ["Giù"] = -3, ["vai su"] = 3 } do
    check(L.order(text) == want, text .. " -> " .. tostring(L.order(text)))
end
for _i, text in ipairs{ "", "What's up?", "up and down", "up, down", "I go up the stairs", "the top", "the end", "one two three", "go", "دو خط",
    "بالا رو نگاه کن", "قیمت‌ها رفت بالا", "sit down", "shut up", "up 0", "go down to the top" } do
    check(L.order(text) == nil, "ordinary speech: " .. text .. " -> " .. tostring(L.order(text)))
end
-- one row per word pair: a sentence "a b c" stands in two rows
local function rowsOf(t)
    local out = {}
    for w in t:gmatch("%S+") do
        if #out > 0 and not out[#out]:find(" ") then out[#out] = out[#out] .. " " .. w else out[#out + 1] = w end
    end
    return out
end
local function shown(ls, at) local o = {} for _i, r in ipairs(L.rowsAt(ls, at, rowsOf, 4) or {}) do o[#o + 1] = r.text end return table.concat(o, "|") end
local ls = {}
for _i, t in ipairs{ "a1", "b1 b2 b3", "c1", "d1", "e1", "f1 f2 f3 f4", "g1" } do ls[#ls + 1] = { text = t } end
local at = L.move(ls, nil, 1, rowsOf, 4)
check(shown(ls, at) == "d1|e1|f1 f2|f3 f4", "one row up: " .. shown(ls, at))
ls[#ls + 1] = { text = "h1" }
check(shown(ls, at) == "d1|e1|f1 f2|f3 f4", "what is read stays while new sentences arrive")
at = L.move(ls, at, 3, rowsOf, 4)
check(shown(ls, at) == "b1 b2|b3|c1|d1", "a page up keeps one row: " .. shown(ls, at))
at = L.move(ls, at, 3, rowsOf, 4)
check(shown(ls, at) == "a1|b1 b2|b3|c1", "it stops at the top, the window full: " .. shown(ls, at))
check(shown(ls, L.move(ls, nil, math.huge, rowsOf, 4)) == "a1|b1 b2|b3|c1", "to the top at once")
at = L.move(ls, at, -2, rowsOf, 4)
check(shown(ls, at) == "b3|c1|d1|e1", "two rows down: " .. shown(ls, at))
check(L.move(ls, at, -99, rowsOf, 4) == nil and L.move(ls, at, -math.huge, rowsOf, 4) == nil, "down past the end: it follows the speech again")
check(L.move(ls, nil, -3, rowsOf, 4) == nil, "down while following: nothing")
check(L.move({ "x", "y" }, nil, 3, rowsOf, 4) == nil and L.move({}, nil, 3, rowsOf, 4) == nil, "all of it shown: nothing to scroll")
local two = { "x", "y1 y2 y3" }
check(shown(two, L.move(two, nil, 3, rowsOf, 4)) == "x|y1 y2|y3", "a sentence that was cut is shown whole")
check(L.rowsAt({}, at, rowsOf, 4) == nil, "its sentence was cleared: following again")
print(string.format("listenwindow: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
