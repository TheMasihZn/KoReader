-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/layoutmap_test.lua   (run from the koreader-kos root; Lua 5.1/LuaJIT or 5.3+)
package.path = "frontend/?.lua;" .. package.path
G_reader_settings = { readSetting = function() end, saveSetting = function() end, isFalse = function() return false end }
package.loaded["ui/data/keyinject"] = package.loaded["ui/data/keyinject"] or { valid = function() return false end, DEFAULT = "qwertyuiopasdfghjklzxcvbnm" }
local L = dofile("frontend/apps/kos/layoutmap.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end
local function has(list, s) for _, v in ipairs(list) do if v == s then return true end end return false end

-- folding
check("arabic yeh", L.fold("علي") == "علی")
check("alef maksura", L.fold("موسى") == "موسی")
check("arabic kaf", L.fold("كتاب") == "کتاب")
check("diacritics", L.fold("كِتَابٌ") == "کتاب")
check("zwnj + tatweel", L.fold("می\u{200C}خواهمـ") == "میخواهم")
check("latin lower", L.fold("CaRd") == "card")
check("persian digits", L.fold("۱۲۳") == "123")

-- wrong layout, the examples from the request
check("persian keyboard -> search", has(L.variants("سثشقزا"), "search"))
check("arabic keyboard -> card", has(L.variants("ؤشقی"), "card"))
check("arabic yeh typed -> card", has(L.variants("ؤشقي"), "card"))
check("english keyboard -> persian", has(L.variants("lhv"), "مار"))
check("as typed first", L.variants("card")[1] == "card")
check("no duplicates", (function()
    local seen = {}
    for _, v in ipairs(L.variants("search")) do if seen[v] then return false end seen[v] = true end
    return true end)())

-- find / contains
local at, which = L.find("Search results.txt", L.variants("سثشقزا"))
check("find re-read variant", at == 1 and which > 1)
at, which = L.find("search", L.variants("search"))
check("find as typed = variant 1", at == 1 and which == 1)
check("contains folded haystack", L.contains("كتابخانه", "کتاب"))
check("contains wrong layout", L.contains("Business card.pdf", "ؤشقی"))
check("no false match", not L.contains("hello", "zzzz"))

-- usearch ranks exact before a re-read match
local Search = dofile("frontend/apps/kos/usearch.lua")
local items = {
    { name = "card.pdf", lname = "card.pdf" },
    { name = "زشقی notes", lname = "زشقی notes" }, -- "card" typed on a Persian keyboard, as a name
    { name = "other", lname = "other" },
}
local r = Search.match(items, "card", 8)
check("usearch finds both", #r == 2)
check("usearch exact first", r[1] and r[1].name == "card.pdf")
r = Search.match(items, "ؤشقی", 8)
check("usearch wrong layout finds card.pdf", r[1] and (r[1].name == "card.pdf" or r[2].name == "card.pdf"))

print(string.format("layoutmap_test: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
