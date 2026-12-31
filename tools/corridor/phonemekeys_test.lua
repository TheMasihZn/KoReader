-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/phonemekeys_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
local PK = dofile("frontend/apps/kos/phonemekeys.lua")
package.loaded["apps/kos/phonemekeys"] = PK

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

-- the table: one sound per key, every script has a letter (or the IPA symbol) for it
local keys, sounds = {}, {}
for _, e in ipairs(PK.KEYS) do
    check("key " .. e.key .. " once", not keys[e.key]); keys[e.key] = true
    check("sound " .. e.ipa .. " on one key", not sounds[e.ipa]); sounds[e.ipa] = true
    for _, s in ipairs(PK.SCRIPTS) do
        check(e.key .. " has a " .. s .. " letter", type(e.letters[s]) == "string" and e.letters[s] ~= "")
    end
end
check("26 letter keys", #PK.KEYS == 26)
check("M is /m/ everywhere", PK.keyFor("m", "fa") == "م" and PK.keyFor("m", "el") == "μ" and PK.keyFor("m", "ru") == "м" and PK.keyFor("m", "ipa") == "m")
check("S is /s/ everywhere", PK.keyFor("s", "fa") == "س" and PK.keyFor("s", "el") == "σ" and PK.keyFor("s", "ru") == "с")
local _, more = PK.keyFor("s", "ipa")
check("IPA long-press on S has ʃ", more[1] == "ʃ")
local _, vmore = PK.keyFor("a", "ipa")
local has_len = false
for _, m in ipairs(vmore) do if m == "ː" then has_len = true end end
check("IPA vowels long-press has length mark", has_len)

-- generated layouts: the same key position gives the same sound in every script
local function letterKeys(layout)
    local out = {}
    for r, row in ipairs(layout.keys) do
        for c, key in ipairs(row) do
            if type(key[2]) == "table" and type(key[2][1]) == "string" then out[r .. ":" .. c] = key[2][1] end
        end
    end
    return out
end
local en = letterKeys(dofile("frontend/ui/data/keyboardlayouts/en_keyboard.lua"))
local layouts = {}
for _, s in ipairs(PK.SCRIPTS) do layouts[s] = letterKeys(PK.layout(s)) end
local compared = 0
for pos, enLetter in pairs(en) do
    local e = PK.entry(enLetter)
    if e then
        for _, s in ipairs(PK.SCRIPTS) do
            compared = compared + 1
            check("layout " .. s .. " " .. pos .. " is /" .. e.ipa .. "/", layouts[s][pos] == (e.letters[s] or e.ipa))
        end
    end
end
check("all 26 letter keys compared in 8 scripts", compared == 26 * 8)

-- converting by sound
check("fa -> en", PK.convert("سلام", "fa", "en") == "slam")
check("fa -> ipa", PK.convert("سلام", "fa", "ipa") == "slam")
check("en -> fa", PK.convert("slam", "en", "fa") == "سلام")
check("round trip fa -> ipa -> en -> fa", PK.convert(PK.convert(PK.convert("مرد", "fa", "ipa"), "ipa", "en"), "en", "fa") == "مرد")
check("digraph read first", PK.convert("shab", "en", "fa") == "شاب")
check("spaces and digits pass through", PK.convert("ba 2", "en", "fa") == "با 2")
check("de sch", PK.convert("schal", "de", "ipa") == "ʃal")
check("ru", PK.convert("мама", "ru", "en") == "mama")
check("all renderings", PK.allRenderings("dam", "en").fa == "دام")

-- search finds a word typed in the other script by sound
local LM = dofile("frontend/apps/kos/layoutmap.lua")
check("search: typed salam in English finds سلام", LM.contains("سلام دنیا", "slam"))

print(string.format("phonemekeys: %d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
