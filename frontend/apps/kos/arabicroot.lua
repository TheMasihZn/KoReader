-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
ArabicRoot: Arabic morphology (also Arabic words inside Persian) as root × pattern.

A word is a root (3 or 4 radicals r1 r2 r3 [r4]) interdigitated with a pattern (wazn): a template
over slots ف ع ل (here written 1 2 3, and 4 for the fourth radical) plus fixed letters.
    k-t-b × 1ا23 (فاعل)  = کاتب        k-t-b × م12و3 (مفعول) = مکتوب
    k-t-b × 12ا3 (فِعال) = کتاب        k-t-b × 123 (فعل)    = کتب
Extraction runs the other way: normalize the word, match it against every pattern, read the radicals
from the slots. Each match is a candidate root with a score:
    score = 2 × (fixed letters matched) − penalties (a stripped suffix or prefix, a dropped weak or
    doubled radical, an assimilated ت).
Equivalence classes make the root a canonical key ("hash"):
    W = و ی ا (weak radicals: قول / قال / مقاله are one root q-W-l)
    ء = hamza on any seat (أ إ ؤ ئ ء; a plain ا as FIRST radical is hamza too: امر = ء-m-r)
So two words are the same family iff their root hashes match (sameFamily also accepts a tie between
equally good readings, e.g. انتظار = افتعال of n-ẓ-r or انفعال of t-ẓ-r).
Handled: weak radicals, doubled roots (حق → ḥ-q-q, محبت → ḥ-b-b), hollow / defective / assimilated
radicals that vanish in writing, افتعال assimilation (ت → ط after ص ض ط ظ, ت → د after د ذ ز,
و + ت → تّ), hamza seats, ة/ه/ت, ی/ي/ى, ک/ك, diacritics, tatweel, ZWNJ, ال, Persian plural and
abstract suffixes. Pure Lua; tested by tools/corridor/arabicroot_test.lua.
]]

local ArabicRoot = {}

local function chars(s)
    local out = {}
    for c in (s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
    return out
end
ArabicRoot.chars = chars

local DROP = {}   -- harakat, tanwin, shadda, sukun, superscript alef, tatweel, ZWNJ, ZWJ
for _, cp in ipairs({ 0x064B, 0x064C, 0x064D, 0x064E, 0x064F, 0x0650, 0x0651, 0x0652, 0x0653,
                       0x0654, 0x0655, 0x0670, 0x0640, 0x200C, 0x200D }) do
    DROP[cp < 0x800 and string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) -- LuaJIT has no utf8.char
        or string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)] = true
end
local MAP = {
    ["ي"] = "ی", ["ى"] = "ی", ["ك"] = "ک", ["ة"] = "ه", ["ۀ"] = "ه",
    ["أ"] = "ء", ["إ"] = "ء", ["ؤ"] = "ء", ["ئ"] = "ء", ["ٱ"] = "ا",
}

--- Letters of the word after normalization (a list). آ becomes ء ا.
function ArabicRoot.normalize(word)
    local out = {}
    for _, c in ipairs(chars(word)) do
        if c == "آ" then
            out[#out + 1] = "ء"; out[#out + 1] = "ا"
        elseif not DROP[c] and not c:match("^%s$") then
            out[#out + 1] = MAP[c] or c
        end
    end
    return out
end

local WEAK = { ["و"] = true, ["ی"] = true, ["ا"] = true }

--- The canonical radical: weak letters → و, hamza → ء; a plain ا as first radical is a hamza.
local function canon(letter, pos)
    if letter == "ا" and pos == 1 then return "ء" end
    if WEAK[letter] then return "و" end
    return letter
end

-- Patterns: digits are slots, other letters are fixed. Order = preference when scores tie.
-- `need` restricts a slot (assimilated افتعال), `fill` gives a radical that is not written.
local P = {
    -- triliteral
    { "123", "فعل" }, { "1ا23", "فاعل" }, { "م12و3", "مفعول" }, { "12ا3", "فعال" },
    { "12ی3", "فعیل" }, { "12ی3ه", "فعیله" }, { "12ی3ت", "فعیلت", strong3 = true }, { "12و3", "فعول" }, { "م123", "مفعل" }, { "م123ه", "مفعله" },
    { "م123ت", "مفعلت", strong3 = true }, { "123ه", "فعله" }, { "123ت", "فعلت", strong3 = true }, { "12ا3ه", "فعاله" },
    { "12ا3ت", "فعالت", strong3 = true }, { "م1ا23", "مفاعل" }, { "م1ا23ه", "مفاعله" }, { "م1ا2ی3", "مفاعیل" },
    { "1وا23", "فواعل" }, { "12اء3", "فعائل" }, { "12ای3", "فعائل" }, { "ا123", "افعل" },
    { "123اء", "فعلاء" }, { "123ان", "فعلان" }, { "123ا", "فعلی" }, { "1ا2و3", "فاعول" },
    { "ت12ی3", "تفعیل" }, { "ت12ی3ه", "تفعیله" }, { "ت123", "تفعل" }, { "ت1ا23", "تفاعل" },
    { "ا12ا3", "افعال" }, { "ا1ت2ا3", "افتعال" }, { "ان12ا3", "انفعال" }, { "است12ا3", "استفعال" },
    { "م12ا3", "مفعال" }, { "مست123", "مستفعل" }, { "م1ت23", "مفتعل" }, { "من123", "منفعل" },
    { "مت1ا23", "متفاعل" }, { "مت123", "متفعل" }, { "م12ی3", "مفعیل" },
    -- افتعال assimilation
    { "ا1ط2ا3", "افتعال (ط)", need = { [1] = { ["ص"] = true, ["ض"] = true, ["ط"] = true, ["ظ"] = true } } },
    { "م1ط23", "مفتعل (ط)", need = { [1] = { ["ص"] = true, ["ض"] = true, ["ط"] = true, ["ظ"] = true } } },
    { "ا1د2ا3", "افتعال (د)", need = { [1] = { ["د"] = true, ["ذ"] = true, ["ز"] = true } } },
    { "م1د23", "مفتعل (د)", need = { [1] = { ["د"] = true, ["ذ"] = true, ["ز"] = true } } },
    { "ات2ا3", "افتعال (و)", fill = { [1] = "و" } }, { "مت23", "مفتعل (و)", fill = { [1] = "و" } },
    -- quadriliteral
    { "1234", "فعلل" }, { "123ا4", "فعلال" }, { "ت1234", "تفعلل" }, { "م1234", "مفعلل" },
    { "1234ه", "فعلله" },
}

local SUFFIXES = { "هایی", "های", "ها", "ات", "ان", "ین", "ون", "یت", "ی" }
local PREFIXES = { "ال" }

local function parse(p)
    local toks = {}
    for _, c in ipairs(chars(p[1])) do
        local d = tonumber(c)
        toks[#toks + 1] = d and { slot = d } or { lit = c }
    end
    return toks
end

-- Variants of each pattern for radicals that are not written: a doubled root writes r2 once
-- (penalty 1), a hollow root drops r2 (و), a defective drops r3 (و), an assimilated drops r1 (و).
local COMPILED = {}
local function compile()
    for order, p in ipairs(P) do
        local toks = parse(p)
        local nslots = 0
        for _, t in ipairs(toks) do if t.slot then nslots = math.max(nslots, t.slot) end end
        local function add(tk, penalty, fill, name)
            COMPILED[#COMPILED + 1] = { toks = tk, n = nslots, penalty = penalty, fill = fill,
                need = p.need, strong3 = p.strong3, name = name, order = order }
        end
        add(toks, 0, p.fill or {}, p[2])
        if nslots == 3 and not p.fill then
            -- doubled: "2 3" adjacent → one letter, r3 = r2
            for i = 1, #toks - 1 do
                if toks[i].slot == 2 and toks[i + 1].slot == 3 then
                    local tk = {}
                    for j, t in ipairs(toks) do if j ~= i + 1 then tk[#tk + 1] = t end end
                    add(tk, 2, { [3] = "=2" }, p[2] .. " (doubled)")
                end
            end
            for _, drop in ipairs({ 2, 3, 1 }) do
                local tk = {}
                for _, t in ipairs(toks) do if t.slot ~= drop then tk[#tk + 1] = t end end
                add(tk, drop == 1 and 2.6 or 2.3, { [drop] = "و" }, p[2] .. " (weak " .. drop .. ")")
            end
        end
    end
end
compile()

local function matchOne(cp, letters)
    if #cp.toks ~= #letters then return nil end
    local r, lits = {}, 0
    for i, t in ipairs(cp.toks) do
        local c = letters[i]
        if t.lit then
            if c ~= t.lit then return nil end
            -- a feminine ه/ت ending is strong evidence of a pattern (محبت = محبة)
            lits = lits + ((i == #letters and (c == "ت" or c == "ه")) and 1.125 or 1)
        else
            if r[t.slot] and r[t.slot] ~= c then return nil end
            r[t.slot] = c
        end
    end
    for slot, v in pairs(cp.fill or {}) do
        if v == "=2" then r[slot] = r[2] else r[slot] = v end
    end
    for slot, allowed in pairs(cp.need or {}) do
        if not allowed[r[slot]] then return nil end
    end
    local rad = {}
    for i = 1, cp.n do
        if not r[i] then return nil end
        rad[i] = canon(r[i], i)
    end
    -- a root needs at least two strong (non-weak) radicals to say anything
    local strong = 0
    for _, x in ipairs(rad) do if x ~= "و" then strong = strong + 1 end end
    if strong < 2 then return nil end
    if cp.strong3 and rad[3] == "و" then return nil end -- a final ت after a weak radical is not this pattern
    return rad, lits
end

local function sub(list, from, to)
    local out = {}
    for i = from, to do out[#out + 1] = list[i] end
    return out
end

local function endsWith(list, suffix)
    local s = chars(suffix)
    if #s >= #list then return false end
    for i = 1, #s do if list[#list - #s + i] ~= s[i] then return false end end
    return true
end

--- Root hash: the radicals joined by "-" (weak = و, hamza = ء).
function ArabicRoot.hashOf(radicals)
    return table.concat(radicals, "-")
end

--- Candidate roots, best first: { { root = {..}, hash = "ک-ت-ب", score = n, pattern = "فعال" }, ... }
function ArabicRoot.candidates(word)
    local base = ArabicRoot.normalize(word)
    local forms = { { letters = base, penalty = 0 } }
    for _, pre in ipairs(PREFIXES) do
        local p = chars(pre)
        if #base > #p + 2 and base[1] == p[1] and base[2] == p[2] then
            forms[#forms + 1] = { letters = sub(base, #p + 1, #base), penalty = 0.5 }
        end
    end
    local n = #forms
    for i = 1, n do
        for _, suf in ipairs(SUFFIXES) do
            local l = forms[i].letters
            if endsWith(l, suf) and #l - #chars(suf) >= 2 then
                forms[#forms + 1] = { letters = sub(l, 1, #l - #chars(suf)), penalty = forms[i].penalty + 1 }
            end
        end
    end
    local best = {}
    for _, f in ipairs(forms) do
        for _, cp in ipairs(COMPILED) do
            local rad, lits = matchOne(cp, f.letters)
            if rad then
                local readings = { rad }
                if rad[2] == "ء" then -- a hollow root writes its weak middle as ئ (قائل = q-w-l)
                    local alt = { (table.unpack or unpack)(rad) }; alt[2] = "و"; readings[2] = alt
                end
                for _, rad in ipairs(readings) do
                local h = ArabicRoot.hashOf(rad)
                local score = 2 * lits - cp.penalty - f.penalty
                local cur = best[h]
                if not cur or score > cur.score or (score == cur.score and cp.order < cur.order) then
                    best[h] = { root = rad, hash = h, score = score, pattern = cp.name, order = cp.order }
                end
                end
            end
        end
    end
    local list = {}
    for _, c in pairs(best) do list[#list + 1] = c end
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.order ~= b.order then return a.order < b.order end
        return a.hash < b.hash
    end)
    return list
end

--- The best root hash of a word, or nil.
function ArabicRoot.hash(word)
    local c = ArabicRoot.candidates(word)[1]
    return c and c.hash
end

--- The hashes tied for best (a word can honestly have two readings).
function ArabicRoot.topHashes(word, margin)
    local list = ArabicRoot.candidates(word)
    local out = {}
    if not list[1] then return out end
    local cut = list[1].score - (margin or 0)
    for _, c in ipairs(list) do
        if c.score >= cut then out[c.hash] = true end
    end
    return out
end

--- Same family iff their best readings share a root hash.
function ArabicRoot.sameFamily(a, b)
    local ha, hb = ArabicRoot.topHashes(a), ArabicRoot.topHashes(b)
    for h in pairs(ha) do if hb[h] then return true end end
    return false
end

--- For search: does any word of `text` share a root with `word`?
function ArabicRoot.textHasFamily(text, word)
    local want = ArabicRoot.topHashes(word)
    if next(want) == nil then return false end
    for w in (text or ""):gmatch("[^%s%p]+") do
        for h in pairs(ArabicRoot.topHashes(w)) do
            if want[h] then return true end
        end
    end
    return false
end

return ArabicRoot
