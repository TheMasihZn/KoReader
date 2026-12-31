-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
PhonemeKeys: keyboards aligned by sound. Every letter key is one phoneme, and every script puts its
letter for that sound on the same key: the M key is /m/ (m, م, μ, м, m), the S key is /s/
(s, س, σ, с, s), and so on. An IPA layout uses the same skeleton, with more sounds on long-press.

One table (KEYS below) is the only source: the layouts ph_ipa, ph_fa, ph_en, ph_ar, ph_el, ph_de,
ph_it, ph_ru are generated from it (frontend/ui/data/keyboardlayouts/ph_*_keyboard.lua), so they can
never drift apart. Text typed in "the wrong" script stays readable: PhonemeKeys.convert re-renders
it into any other script by sound, through the same table (also used by LayoutMap search).

Each entry: key = the QWERTY position (letter of the English keyboard), ipa = its sound, then the
letter(s) for that sound per script, and `more` = other sounds on that key's long-press, each with
its own letters. A script without a letter for a sound shows the IPA symbol.
Tested by tools/corridor/phonemekeys_test.lua.
]]

local PhonemeKeys = {}

PhonemeKeys.SCRIPTS = { "ipa", "fa", "en", "ar", "el", "de", "it", "ru" }

PhonemeKeys.NAMES = {
    ipa = "IPA (sound keys)",
    fa = "فارسی (sound keys)",
    en = "English (sound keys)",
    ar = "العربية (sound keys)",
    el = "Ελληνικά (sound keys)",
    de = "Deutsch (sound keys)",
    it = "Italiano (sound keys)",
    ru = "Русский (sound keys)",
}

-- key, ipa, fa, en, ar, el, de, it, ru; more = { { ipa, fa, en, ar, el, de, it, ru }, ... }
local K = {
    { "q", "q",  "ق", "q",  "ق", "κ",  "k",  "q",  "к", more = { { "ʔ", "ء", "'", "ء", "'", "'", "'", "ъ" }, { "ɢ", "غ", "g", "غ", "γ", "g", "g", "г" } } },
    { "w", "w",  "و", "w",  "و", "ου", "u",  "u",  "у" },
    { "e", "e",  "ِ", "e",  "ِ", "ε",  "e",  "e",  "е", more = { { "ɛ", "ِ", "e", "ِ", "ε", "ä", "è", "э" }, { "ə", "ِ", "a", "ِ", "ε", "e", "e", "ы" } } },
    { "r", "r",  "ر", "r",  "ر", "ρ",  "r",  "r",  "р", more = { { "ɾ", "ر", "r", "ر", "ρ", "r", "r", "р" }, { "ʁ", "غ", "r", "غ", "ρ", "r", "r", "р" } } },
    { "t", "t",  "ت", "t",  "ت", "τ",  "t",  "t",  "т", more = { { "tˤ", "ط", "t", "ط", "τ", "t", "t", "т" }, { "θ", "ث", "th", "ث", "θ", "th", "t", "т" } } },
    { "y", "j",  "ی", "y",  "ي", "γι", "j",  "i",  "й" },
    { "u", "u",  "و", "u",  "و", "ου", "u",  "u",  "у", more = { { "ʊ", "ُ", "u", "ُ", "ου", "u", "u", "у" }, { "y", "ü", "ü", "و", "υ", "ü", "u", "ю" } } },
    { "i", "i",  "ی", "i",  "ي", "ι",  "i",  "i",  "и", more = { { "ɪ", "ِ", "i", "ِ", "ι", "i", "i", "и" } } },
    { "o", "o",  "ُ", "o",  "ُ", "ο",  "o",  "o",  "о", more = { { "ɔ", "ُ", "o", "ُ", "ο", "o", "ò", "о" }, { "ø", "ö", "ö", "و", "ο", "ö", "o", "ё" } } },
    { "p", "p",  "پ", "p",  "پ", "π",  "p",  "p",  "п" },
    { "a", "a",  "ا", "a",  "ا", "α",  "a",  "a",  "а", more = { { "ɑ", "آ", "a", "آ", "α", "a", "a", "а" }, { "æ", "َ", "a", "َ", "α", "ä", "a", "я" }, { "ʕ", "ع", "'", "ع", "'", "'", "'", "'" } } },
    { "s", "s",  "س", "s",  "س", "σ",  "s",  "s",  "с", more = { { "ʃ", "ش", "sh", "ش", "σ", "sch", "sc", "ш" }, { "sˤ", "ص", "s", "ص", "σ", "s", "s", "с" } } },
    { "d", "d",  "د", "d",  "د", "ντ", "d",  "d",  "д", more = { { "ð", "ذ", "th", "ذ", "δ", "d", "d", "д" }, { "dˤ", "ض", "d", "ض", "ντ", "d", "d", "д" } } },
    { "f", "f",  "ف", "f",  "ف", "φ",  "f",  "f",  "ф" },
    { "g", "g",  "گ", "g",  "ج", "γκ", "g",  "g",  "г", more = { { "ɣ", "غ", "gh", "غ", "γ", "g", "g", "г" } } },
    { "h", "h",  "ه", "h",  "ه", "χ",  "h",  "h",  "х", more = { { "ħ", "ح", "h", "ح", "χ", "h", "h", "х" } } },
    { "j", "dʒ", "ج", "j",  "ج", "τζ", "dsch", "gi", "дж", more = { { "ʒ", "ژ", "zh", "ج", "ζ", "j", "g", "ж" } } },
    { "k", "k",  "ک", "k",  "ك", "κ",  "k",  "c",  "к" },
    { "l", "l",  "ل", "l",  "ل", "λ",  "l",  "l",  "л" },
    { "z", "z",  "ز", "z",  "ز", "ζ",  "s",  "s",  "з", more = { { "zˤ", "ظ", "z", "ظ", "ζ", "s", "s", "з" }, { "ð", "ذ", "th", "ذ", "δ", "d", "d", "д" } } },
    { "x", "x",  "خ", "kh", "خ", "χ",  "ch", "h",  "х", more = { { "χ", "خ", "kh", "خ", "χ", "ch", "h", "х" } } },
    { "c", "tʃ", "چ", "ch", "تش", "τσ", "tsch", "ci", "ч", more = { { "ts", "تس", "ts", "تس", "τσ", "z", "z", "ц" } } },
    { "v", "v",  "و", "v",  "ف", "β",  "w",  "v",  "в" },
    { "b", "b",  "ب", "b",  "ب", "μπ", "b",  "b",  "б" },
    { "n", "n",  "ن", "n",  "ن", "ν",  "n",  "n",  "н", more = { { "ŋ", "نگ", "ng", "نج", "γκ", "ng", "n", "н" }, { "ɲ", "نی", "ny", "ني", "νι", "nj", "gn", "нь" } } },
    { "m", "m",  "م", "m",  "م", "μ",  "m",  "m",  "м" },
}

-- IPA only: stress and length marks on the long-press of the vowel keys
PhonemeKeys.IPA_MARKS = { "ː", "ˈ", "ˌ", "ʰ", "̃" }

local column = {}
for i, s in ipairs(PhonemeKeys.SCRIPTS) do column[s] = i + 1 end

PhonemeKeys.KEYS = {}
for _, row in ipairs(K) do
    local entry = { key = row[1], ipa = row[2], letters = {}, more = {} }
    for s, c in pairs(column) do entry.letters[s] = row[c] end
    for _, m in ipairs(row.more or {}) do
        local v = { ipa = m[1], letters = { ipa = m[1] } }
        for i, s in ipairs(PhonemeKeys.SCRIPTS) do if s ~= "ipa" then v.letters[s] = m[i] end end
        entry.more[#entry.more + 1] = v
    end
    PhonemeKeys.KEYS[#PhonemeKeys.KEYS + 1] = entry
end

local by_key = {}
for _, e in ipairs(PhonemeKeys.KEYS) do by_key[e.key] = e end

--- The entry for a QWERTY letter position ("m" -> { ipa = "m", letters = {...}, more = {...} }).
function PhonemeKeys.entry(key) return by_key[key] end

--- What the key at QWERTY position `key` writes in `script`, and its long-press list.
function PhonemeKeys.keyFor(key, script)
    local e = by_key[key]
    if not e then return nil end
    local more = {}
    for _, m in ipairs(e.more) do more[#more + 1] = m.letters[script] or m.ipa end
    if script == "ipa" and e.ipa:match("^[aeiouy]") then
        for _, mark in ipairs(PhonemeKeys.IPA_MARKS) do more[#more + 1] = mark end
    end
    return e.letters[script] or e.ipa, more
end

---------------------------------------------------------------- converting text by sound

-- letters of one script -> sound, longest letters first (so "sch" wins over "s")
local readers = {}
local function readerFor(script)
    if readers[script] then return readers[script] end
    local list, seen = {}, {}
    local function add(letters, ipa)
        local l = letters and letters[script]
        if l and l ~= "" and not seen[l] then seen[l] = true; list[#list + 1] = { l, ipa } end
    end
    -- base sounds first, so a letter shared with a long-press sound reads as the base sound
    for _, e in ipairs(PhonemeKeys.KEYS) do add(e.letters, e.ipa) end
    for _, e in ipairs(PhonemeKeys.KEYS) do for _, m in ipairs(e.more) do add(m.letters, m.ipa) end end
    table.sort(list, function(a, b) return #a[1] > #b[1] end)
    readers[script] = list
    return list
end

local writers = {}
local function writerFor(script)
    if writers[script] then return writers[script] end
    local map = {}
    for _, e in ipairs(PhonemeKeys.KEYS) do
        map[e.ipa] = map[e.ipa] or e.letters[script] or e.ipa
        for _, m in ipairs(e.more) do map[m.ipa] = map[m.ipa] or m.letters[script] or m.ipa end
    end
    writers[script] = map
    return map
end

--- Text in `from` script -> list of IPA sounds (characters that are no letter pass through as-is).
function PhonemeKeys.toSounds(text, from)
    local list = readerFor(from)
    local out, i = {}, 1
    while i <= #text do
        local hit
        for _, pair in ipairs(list) do
            local l = pair[1]
            if text:sub(i, i + #l - 1) == l then hit = pair; break end
        end
        if hit then
            out[#out + 1] = hit[2]; i = i + #hit[1]
        else
            -- one UTF-8 character as is (spaces, digits, punctuation)
            local c = text:match("^[%z\1-\127\194-\244][\128-\191]*", i)
            out[#out + 1] = { c }; i = i + #c
        end
    end
    return out
end

--- Sounds (from toSounds) -> text in `to` script.
function PhonemeKeys.fromSounds(sounds, to)
    local map = writerFor(to)
    local out = {}
    for _, s in ipairs(sounds) do
        if type(s) == "table" then out[#out + 1] = s[1] else out[#out + 1] = map[s] or s end
    end
    return table.concat(out)
end

--- Re-renders `text` from one script to another by sound: convert("سلام", "fa", "en") == "slam".
function PhonemeKeys.convert(text, from, to)
    if from == to then return text end
    return PhonemeKeys.fromSounds(PhonemeKeys.toSounds(text, from), to)
end

--- Every script's rendering of `text` read as `from` (for search: one query, all scripts).
function PhonemeKeys.allRenderings(text, from)
    local sounds = PhonemeKeys.toSounds(text, from)
    local out = {}
    for _, s in ipairs(PhonemeKeys.SCRIPTS) do
        if s ~= from then out[s] = PhonemeKeys.fromSounds(sounds, s) end
    end
    return out
end

---------------------------------------------------------------- keyboard layouts

local DIRS = { "north", "east", "south", "west", "northeast", "northwest", "southeast", "southwest" }

local function popup(label, more)
    local p = { label }
    for i, m in ipairs(more or {}) do
        if DIRS[i] then p[DIRS[i]] = m end
    end
    return p
end

--- A KOReader keyboard for `script`: the English layout with each letter key replaced by the
-- letter for that key's sound (long-press: the other sounds on that key). Symbols, numbers and the
-- bottom row stay as on the English keyboard.
function PhonemeKeys.layout(script)
    local en = dofile("frontend/ui/data/keyboardlayouts/en_keyboard.lua")
    for _, row in ipairs(en.keys) do
        for _, key in ipairs(row) do
            local upper, lower = key[1], key[2]
            local c = type(lower) == "table" and lower[1]
            if type(c) == "string" and c:match("^%l$") and type(upper) == "table" and upper[1] == c:upper() then
                local label, more = PhonemeKeys.keyFor(c, script)
                if label then
                    local up = label
                    if script == "en" or script == "de" or script == "it" or script == "ru" or script == "el" then
                        up = label:upper() -- ASCII only; other scripts have no case
                        if script == "ru" or script == "el" then up = label end
                    end
                    key[1] = popup(up, more)
                    key[2] = popup(label, more)
                end
            end
        end
    end
    en.phoneme_script = script
    return en
end

return PhonemeKeys
