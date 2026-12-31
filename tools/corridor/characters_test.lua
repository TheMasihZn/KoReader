-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- All characters (apps/kos/characters.lua): words, groups, outlines.   luajit tools/corridor/characters_test.lua ]]
package.path = "frontend/?.lua;" .. package.path
local C = require("apps/kos/characters")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local list, groups, codes = C.list(), {}, {}
for _, g in ipairs(C.GROUPS) do groups[g] = 0 end
check(#list > 4000, "all of them: " .. #list)
for _, c in ipairs(list) do
    check(groups[c.family], c.formula .. ": group " .. tostring(c.family)) groups[c.family] = groups[c.family] + 1
    check(not codes[c.code], c.formula .. " is there twice") codes[c.code] = true
    local ok = #c.rings > 0
    for _, r in ipairs(c.rings) do for _, v in ipairs(r) do if v < 3.9 or v > 96.1 or v ~= v then ok = false end end end
    check(ok, c.formula .. ": an outline on the sheet")
end
for g, k in pairs(groups) do check(k > 10, g .. " has " .. k) end
for query, char in pairs{ ["red heart"] = "❤", ["U+2192"] = "→", ["→"] = "→", ["cuore rosso"] = "❤", ["قلب قرمز"] = "❤", dollaro = "$" } do
    local r = C.search(list, query)
    local found = false
    for i = 1, math.min(8, #r) do found = found or list[r[i]].char == char end
    check(found, query .. " finds " .. char)
end
check(#C.search(list, "no such thing") == 0, "nothing")
check(#C.search(list, "", "arrows") == groups.arrows, "a group")
check(C.plain("كتاب‌ي") == "کتاب ی", "Persian letters in one form")
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
