-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/wordforms_test.lua  (from KoReader's root)
package.path = "frontend/?.lua;" .. package.path
local W = require("apps/kos/wordforms")
local checks, fails = 0, 0
local function check(ok, what) checks = checks + 1 if not ok then fails = fails + 1 print("FAIL " .. what) end end
local C = W.chars

-- one Backspace takes a whole emoji
local function last(s) local cs = C(s) return W.lastCluster(cs, #cs + 1) end
check(last("abc") == 1, "a letter is one")
check(last("hi 🍕") == 1, "pizza is one code point")
check(last("👍🏽") == 2, "skin tone joins")
check(last("x👨‍👩‍👧") == 5, "family: three people and two joiners")
check(last("🇮🇹") == 2, "flag: two regional letters")
check(last("🇮🇹🇩🇪") == 2, "two flags: only the last")
check(last("1️⃣") == 3, "keycap")
check(last("❤️") == 2, "heart with variation selector")
check(last("🏴󠁧󠁢󠁳󠁣󠁴󠁿") == 7, "tag flag (Scotland)")
check(last("سلام") == 1, "Persian letter is one")
check(last("") == 0, "empty")
check(last("👩‍💻") == 3, "woman technologist")

-- when may a word be replaced
check(W.mayReplace(" ", " "), "word after a space, ended by a space")
check(W.mayReplace(nil, "!"), "at the start, ended by !")
check(not W.mayReplace("/", " "), "a path part stays")
check(not W.mayReplace("@", " "), "a mail or mention stays")
check(not W.mayReplace(" ", "."), "a dot may be a file name: stays")
check(W.mayReplace(" ", "؟"), "Persian question mark ends a word")

-- lists
local em = W.parseEmoji("# head\npizza\t🍕 🍄\t🍕\ncar\t🚗 🚕\t\n")
local own = W.parseOwn("brb\tbe right back\nsig\tmasih\\nUniOS\ncode\t```lua\\n```\tcode\ncode\t`x`\n")
check(em.pizza.sure == "🍕" and #em.pizza.forms == 2, "emoji list")
check(em.car.sure == nil, "no sure emoji: only suggested")
check(own.sig.forms[1].form == "masih\nUniOS", "own form with a new line")
check(own.code.sure == nil and #own.code.forms == 2 and own.code.forms[1].kind == "code", "two own forms: none sure")
local f, sure = W.find({ own, em }, "en", "Pizza", 3)
check(sure == "🍕" and f[1].form == "🍕", "find is case blind, sure first")
f, sure = W.find({ own, em }, "en", "brb", 3)
check(sure == "be right back", "own form is sure")
f, sure = W.find({ own, em }, "en", "pizza", 3, { pizza = true })
check(sure == nil and f[1].form == "🍕", "a word brought back is only suggested")
check(W.norm("fa", "كيك") == "کیک", "Arabic kaf and yeh become Persian")

-- the eye: forms <-> words, cursor kept
local text = C("I want 🍕 and 🍕 now")
local swaps = { { word = "pizza", form = "🍕" }, { word = "pizza", form = "🍕" } }
local out, cur, kept = W.swap(text, #text + 1, swaps, true)
check(table.concat(out) == "I want pizza and pizza now" and cur == #out + 1 and #kept == 2, "show words")
local back, cur2 = W.swap(out, cur, kept, false)
check(table.concat(back) == "I want 🍕 and 🍕 now" and cur2 == #back + 1, "and back")
out, cur = W.swap(C("🍕 by hand, then 🍕"), 3, { { word = "pizza", form = "🍕" } }, true)
check(table.concat(out) == "pizza by hand, then 🍕" and cur == 7, "first one found; cursor moves by the difference")
out, cur, kept = W.swap(C("deleted"), 1, { { word = "pizza", form = "🍕" } }, true)
check(table.concat(out) == "deleted" and #kept == 0, "a deleted form is dropped")

-- real lists
local maps = W.maps("en")
f, sure = W.find(maps, "en", "pizza", 3)
check(sure == "🍕", "en: pizza is sure")
maps = W.maps("fa_IR")
f, sure = W.find(maps, "fa", "گربه", 3)
check(sure == "🐈", "fa: cat is sure")
maps = W.maps("it")
f, sure = W.find(maps, "it", "amore", 3)
check(sure == nil and #f == 3, "it: love only suggested")
check(W.maps("ru") == nil, "a language without a list")

-- the shipped lists: a sure form is always a real emoji (a pictograph), never a sign such as ∵ ≬ § % , .
-- and no frequent word (function words above all) is ever replaced
local signs = 0
for _, lang in ipairs({ "en", "fa", "it", "de" }) do
    local f = io.open("frontend/apps/kos/emoji/" .. lang .. ".tsv")
    local map = W.parseEmoji(f:read("*a")) f:close()
    for word, e in pairs(map) do
        if e.sure then
            local n = W.codepoint(W.chars(e.sure)[1])
            if not (n >= 0x1F000 or (n >= 0x2300 and n <= 0x2BFF)) then signs = signs + 1 print("sign as sure", lang, word, e.sure) end
        end
        for _, fm in ipairs(e.forms) do
            local n = W.codepoint(W.chars(fm.form)[1])
            if n < 0x2000 and n ~= 0xA9 and n ~= 0xAE then signs = signs + 1 print("not an emoji", lang, word, fm.form) end
        end
    end
    local hits = {}
    for line in io.lines("tools/corridor/frequent_words.tsv") do
        local l, words = line:match("^(%a%a)\t(.*)$")
        if l == lang then
            for w in words:gmatch("%S+") do
                local _, sure = W.find({ map }, lang, w, 3)
                if sure then hits[#hits + 1] = w .. " " .. sure end
            end
        end
    end
    check(#hits == 0, lang .. ": frequent words never replaced (" .. table.concat(hits, ", ") .. ")")
end
check(signs == 0, "only real emojis")
for _, w in ipairs({ "در", "کره", "زبان", "تاس", "باشه", "اطلاعات" }) do
    local _, sure = W.find(W.maps("fa"), "fa", w, 3)
    check(sure == nil, "fa: " .. w .. " stays a word")
end
for _, w in ipairs({ "squadra", "batteria", "ancora", "perché", "case", "tra", "quindi" }) do
    local _, sure = W.find(W.maps("it"), "it", w, 3)
    check(sure == nil, "it: " .. w .. " stays a word")
end
for _, w in ipairs({ "because", "between", "cancer", "period", "original" }) do
    local _, sure = W.find(W.maps("en"), "en", w, 3)
    check(sure == nil, "en: " .. w .. " stays a word")
end
for _, w in ipairs({ "element", "komma", "kreuz" }) do
    local _, sure = W.find(W.maps("de"), "de", w, 3)
    check(sure == nil, "de: " .. w .. " stays a word")
end

print(string.format("wordforms: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
