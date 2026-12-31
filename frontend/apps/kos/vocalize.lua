-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Vocalize: one record per Persian word, holding the consonants and the vowels together.
Written Persian drops the short vowels (سلام could be salam, selam, solam...). Every Persian word we
store (transcripts, glossary, refs, the keyboards' sound map) keeps:
    word       the written form, normalized (ي→ی, ك→ک, no harakat)
    vocalized  the same letters with harakat filled in (سَلام)
    ipa        the full pronunciation (sælɒːm)
    status     guessed | heard | confirmed | written
    source     how the vowels were found: wazn:<pattern>, rules, heard, written, Masih
Records live in Q/voice/lexicon.tsv. The file is append-only: a later row for the same word
replaces the earlier one.

How vowels are found, best first:
  written    the word was typed with harakat: they are kept.
  heard      the IPA stream heard him say it: if its consonants match the word's, its vowels win.
  wazn       an Arabic word on a known pattern (apps/kos/arabicroot.lua): the pattern carries its
             vowels (فاعل = 1ɒː2e3, so کاتب = kɒːteb, مفعول = mæ12uː3, so مکتوب = mæktuːb).
  rules      Persian syllables are CV(C)(C): a consonant that starts a syllable and is followed by
             another consonant gets a short vowel (æ by default).
Tested by tools/corridor/vocalize_test.lua.
]]

local QTsv = require("apps/kos/qtsv")

local Vocalize = {}

Vocalize.HEADER = { "word", "vocalized", "ipa", "status", "source", "updated" }

local function chars(s)
    local out = {}
    for c in (s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
    return out
end

local FATHA, KASRA, DAMMA, SHADDA, SUKUN = "َ", "ِ", "ُ", "ّ", "ْ"
local HARAKA_OF = { ["æ"] = FATHA, ["a"] = FATHA, ["e"] = KASRA, ["i"] = KASRA, ["ɛ"] = KASRA, ["o"] = DAMMA, ["u"] = DAMMA }
local VOWEL_OF = { [FATHA] = "æ", [KASRA] = "e", [DAMMA] = "o" }

local CONS = {
    ["ب"] = "b", ["پ"] = "p", ["ت"] = "t", ["ث"] = "s", ["ج"] = "dʒ", ["چ"] = "tʃ", ["ح"] = "h",
    ["خ"] = "x", ["د"] = "d", ["ذ"] = "z", ["ر"] = "r", ["ز"] = "z", ["ژ"] = "ʒ", ["س"] = "s",
    ["ش"] = "ʃ", ["ص"] = "s", ["ض"] = "z", ["ط"] = "t", ["ظ"] = "z", ["ع"] = "ʔ", ["غ"] = "ɣ",
    ["ف"] = "f", ["ق"] = "ɢ", ["ک"] = "k", ["گ"] = "ɡ", ["ل"] = "l", ["م"] = "m", ["ن"] = "n",
    ["ء"] = "ʔ", ["أ"] = "ʔ", ["ؤ"] = "ʔ", ["ئ"] = "ʔ", ["إ"] = "ʔ",
}
local NORM = { ["ي"] = "ی", ["ى"] = "ی", ["ك"] = "ک", ["ة"] = "ه", ["ۀ"] = "ه" }
local DROP = { ["ـ"] = true, ["‌"] = true, ["‍"] = true }

--- Normalized letters and any harakat that were written: letters[i], marks[i] (vowel after it, or
-- "" for sukun, or nil), shadda[i].
local function read(word)
    local letters, marks, shadda = {}, {}, {}
    for _, c in ipairs(chars(word)) do
        if VOWEL_OF[c] then marks[#letters] = VOWEL_OF[c]
        elseif c == SUKUN then marks[#letters] = ""
        elseif c == SHADDA then shadda[#letters] = true
        elseif not DROP[c] and not c:match("^%s$") then letters[#letters + 1] = NORM[c] or c end
    end
    return letters, marks, shadda
end

function Vocalize.normalize(word)
    return table.concat((read(word)))
end

-- IPA tokens (multi-letter symbols first)
local MULTI = { "dʒ", "tʃ", "ɒː", "iː", "uː", "eː", "oː" }
function Vocalize.ipaTokens(ipa)
    local out, i = {}, 1
    local cs = chars(ipa)
    while i <= #cs do
        local two = cs[i] .. (cs[i + 1] or "")
        local hit
        for _, m in ipairs(MULTI) do if two == m then hit = m end end
        if hit then out[#out + 1] = hit; i = i + 2
        elseif not cs[i]:match("^[%s|‖ˈˌ]$") then out[#out + 1] = cs[i]; i = i + 1
        else i = i + 1 end
    end
    return out
end

local SHORT = { ["æ"] = true, ["e"] = true, ["o"] = true, ["a"] = true, ["i"] = true, ["u"] = true, ["ɛ"] = true }
local VOWEL = { ["æ"] = true, ["e"] = true, ["o"] = true, ["ɒː"] = true, ["iː"] = true, ["uː"] = true, ["a"] = true, ["i"] = true, ["u"] = true, ["ɑ"] = true, ["ɒ"] = true }

--- The consonants of an IPA string, with sounds that Persian letters share folded (θ→s, ð→z, q→ɢ).
function Vocalize.skeleton(ipa)
    local fold = { ["θ"] = "s", ["ð"] = "z", ["q"] = "ɢ", ["ɣ"] = "ɢ", ["g"] = "ɡ", ["w"] = "v", ["ħ"] = "h", ["ʕ"] = "ʔ" }
    local out = {}
    for _, t in ipairs(Vocalize.ipaTokens(ipa)) do
        if not VOWEL[t] and t ~= "ː" then
            t = fold[t] or t
            if out[#out] ~= t then out[#out + 1] = t end -- a doubled consonant is one in the skeleton
        end
    end
    return table.concat(out, " ")
end

---------------------------------------------------------------- the letters as segments

-- Each letter becomes a segment: { c = consonant IPA } or { v = long vowel } or { c = "ʔ", v = ... }.
local function segments(letters, marks, shadda)
    local seg = {}
    local n = #letters
    for i, L in ipairs(letters) do
        local prev_is_cons = seg[#seg] and seg[#seg].c and not seg[#seg].v and not seg[#seg].after
        local s
        if L == "آ" then s = { c = "ʔ", v = "ɒː" }
        elseif L == "ا" then
            if i == 1 then s = { c = "ʔ" } else s = { v = "ɒː" } end
        elseif L == "و" then
            if i > 1 and letters[i - 1] == "خ" and letters[i + 1] == "ا" then s = { silent = true } -- خوا = xɒː
            elseif i == 1 or not prev_is_cons or marks[i] then s = { c = "v" }
            elseif i == n then s = { v = "uː" }
            else s = { v = "uː" } end
        elseif L == "ی" then
            if i == 1 or not prev_is_cons or marks[i] then s = { c = "j" } else s = { v = "iː" } end
        elseif L == "ه" then
            if i == n and n > 2 and prev_is_cons then s = { v = "e", silent_h = true } else s = { c = "h" } end
        else
            s = { c = CONS[L] or L }
        end
        s.letter = L
        s.mark = marks[i]
        s.shadda = shadda[i]
        seg[#seg + 1] = s
    end
    -- a long vowel between two vowels is a consonant (پاییز: ی between ا and ی is j)
    for i, s in ipairs(seg) do
        if s.v and not s.c and (s.letter == "ی" or s.letter == "و") and seg[i - 1] and seg[i - 1].v then
            s.c, s.v = (s.letter == "ی") and "j" or "v", nil
        end
    end
    return seg
end

--- Rules: fills short vowels so every syllable has one. Returns the segments with s.after set.
local function fillByRules(seg)
    local need = true -- the current syllable has no vowel yet
    for i, s in ipairs(seg) do
        if s.silent then
            -- nothing
        elseif s.mark ~= nil then
            s.after = s.mark ~= "" and s.mark or nil
            need = false
        elseif s.v then
            need = false
            if s.c then need = false end
        else
            local nxt = seg[i + 1]
            while nxt and nxt.silent do nxt = seg[i + 2] end
            local next_vowel = nxt and nxt.v and not nxt.c
            if need then
                if not next_vowel then s.after = "æ"; need = false end
            else
                if next_vowel then need = true -- onset of the next syllable
                elseif nxt and i + 1 < #seg then need = true end -- coda; the next consonant starts one
            end
        end
    end
    return seg
end

local function render(seg)
    local script, ipa = {}, {}
    for _, s in ipairs(seg) do
        local text = s.letter
        if s.shadda then text = text .. SHADDA end
        if s.after then text = text .. (HARAKA_OF[s.after] or "") end
        script[#script + 1] = text
        if not s.silent then
            if s.c then ipa[#ipa + 1] = s.c; if s.shadda then ipa[#ipa + 1] = s.c end end
            if s.v then ipa[#ipa + 1] = s.v end
            if s.after then ipa[#ipa + 1] = s.after end
        end
    end
    return table.concat(script), table.concat(ipa)
end

---------------------------------------------------------------- vowels from a known IPA (heard or wazn)

--- Puts the vowels of `ipa` onto the letters. Returns vocalized, ipa if the consonants line up.
local function alignTo(letters, ipa)
    local toks = Vocalize.ipaTokens(ipa)
    local seg = segments(letters, {}, {})
    local j = 1
    local function eat(t) if toks[j] == t then j = j + 1; return true end end
    for idx, s in ipairs(seg) do
        s.after = nil
        if s.silent then
            -- nothing
        elseif s.v and not s.c then
            -- written long vowel: accept it, or a different vowel he really said (ا as æ)
            if VOWEL[toks[j] or ""] then s.v = toks[j]; j = j + 1 else return nil end
        else
            local c = s.c
            if s.letter == "ا" and j == 1 and toks[1] and VOWEL[toks[1]] then
                c = nil -- he said the vowel without a glottal stop
            elseif not eat(c) then
                -- و / ی written as consonant but said as a vowel, or the other way
                if (s.letter == "و" or s.letter == "ی") and VOWEL[toks[j] or ""] then
                    s.c, s.v = nil, toks[j]; j = j + 1
                    goto continue
                end
                local folded = Vocalize.skeleton(toks[j] or "")
                if folded ~= Vocalize.skeleton(c) then return nil end
                j = j + 1
            end
            if toks[j] and toks[j] == c then s.shadda = true; j = j + 1 end
            if toks[j] and SHORT[toks[j]] and not (seg[idx + 1] and seg[idx + 1].v and not seg[idx + 1].c) then
                s.after = toks[j]; j = j + 1
            end
        end
        ::continue::
    end
    if j <= #toks then return nil end
    return render(seg)
end

-- Arabic patterns and their vowels (strong roots only): slot digits are the radicals.
Vocalize.WAZN = {
    ["فاعل"] = "1ɒː2e3", ["مفعول"] = "mæ12uː3", -- فعال is فِعال (کتاب) or فَعال (سلام): left to rules + hearing
    ["فعیل"] = "1æ2iː3",
    ["فعیله"] = "1æ2iː3e", ["فعیلت"] = "1æ2iː3æt", ["فعول"] = "1o2uː3", ["مفعله"] = "mæ12æ3e",
    ["مفعلت"] = "mæ12æ3æt", ["فعلت"] = "1æ23æt", ["فعاله"] = "1e2ɒː3e", ["فعالت"] = "1e2ɒː3æt",
    ["مفاعل"] = "mæ1ɒː2e3", ["مفاعله"] = "mo1ɒː2e3e", ["مفاعیل"] = "mæ1ɒː2iː3", ["افعل"] = "ʔæ12æ3",
    ["تفعیل"] = "tæ12iː3", ["تفعیله"] = "tæ12iː3e", ["تفعل"] = "tæ1æ22o3", ["تفاعل"] = "tæ1ɒː2o3",
    ["افعال"] = "ʔe12ɒː3", ["افتعال"] = "ʔe1te2ɒː3", ["افتعال (ط)"] = "ʔe1te2ɒː3",
    ["افتعال (د)"] = "ʔe1de2ɒː3", ["انفعال"] = "ʔen1e2ɒː3", ["استفعال"] = "ʔeste12ɒː3",
    ["مستفعل"] = "mostæ12e3", ["مفتعل"] = "mo1tæ2e3", ["منفعل"] = "mon1æ2e3",
    ["متفاعل"] = "motæ1ɒː2e3", ["متفعل"] = "motæ1æ22e3", ["فعلان"] = "1æ23ɒːn",
}

local function waznIpa(word)
    local ok, AR = pcall(require, "apps/kos/arabicroot")
    if not ok then return nil end
    local c = AR.candidates(word)[1]
    if not c or c.score < 2 or #c.root ~= 3 then return nil end
    local tmpl = Vocalize.WAZN[c.pattern]
    if not tmpl then return nil end
    for _, r in ipairs(c.root) do if r == "و" or r == "ء" then return nil end end -- weak or hamza: pattern vowels shift
    local out = tmpl:gsub("%d", function(d) return CONS[c.root[tonumber(d)]] or "?" end)
    if out:find("?", 1, true) then return nil end
    return out, c.pattern
end

---------------------------------------------------------------- public

--- Best guess for a written word: { word, vocalized, ipa, status, source }.
function Vocalize.guess(word)
    local letters, marks, shadda = read(word)
    local w = table.concat(letters)
    local written = next(marks) ~= nil or next(shadda) ~= nil
    if not written then
        local ipa, pattern = waznIpa(w)
        if ipa then
            local voc, aligned = alignTo(letters, ipa)
            if voc then return { word = w, vocalized = voc, ipa = aligned, status = "guessed", source = "wazn:" .. pattern } end
        end
    end
    local voc, ipa = render(fillByRules(segments(letters, marks, shadda)))
    return { word = w, vocalized = voc, ipa = ipa, status = written and "written" or "guessed",
        source = written and "written" or "rules" }
end

--- He said this word as `heard` (IPA from the stream): its vowels win when its consonants match.
-- Returns the record with status "heard", or nil if the sound does not fit the letters.
function Vocalize.fromHeard(word, heard)
    local letters = read(word)
    local voc, ipa = alignTo(letters, heard)
    if not voc then return nil end
    return { word = table.concat(letters), vocalized = voc, ipa = ipa, status = "heard", source = "heard" }
end

function Vocalize.path(q_root) return (q_root or "/sdcard/Q") .. "/voice/lexicon.tsv" end

--- All stored records, word → latest record.
function Vocalize.load(q_root)
    local by = {}
    for _, r in ipairs((QTsv.read(Vocalize.path(q_root)))) do by[r.word] = r end
    return by
end

local RANK = { guessed = 1, written = 2, heard = 3, confirmed = 4 }

--- Stores a record unless a better one (confirmed beats heard beats written beats guessed) exists.
function Vocalize.store(q_root, rec, existing)
    existing = existing or Vocalize.load(q_root)
    local old = existing[rec.word]
    if old and (RANK[old.status] or 0) > (RANK[rec.status] or 0) then return false end
    if old and old.vocalized == rec.vocalized and old.status == rec.status then return false end
    rec.updated = rec.updated or os.date("!%Y-%m-%dT%H:%M:%SZ")
    QTsv.mkdirs((q_root or "/sdcard/Q") .. "/voice")
    QTsv.append(Vocalize.path(q_root), Vocalize.HEADER, rec)
    existing[rec.word] = rec
    return true
end

--- The record for a word: stored, else guessed (and stored as guessed).
function Vocalize.get(q_root, word, existing)
    existing = existing or Vocalize.load(q_root)
    local w = Vocalize.normalize(word)
    if existing[w] then return existing[w] end
    local rec = Vocalize.guess(word)
    Vocalize.store(q_root, rec, existing)
    return rec
end

--- He heard / said it: confirm from the IPA stream when it fits.
function Vocalize.hear(q_root, word, heard, existing)
    local rec = Vocalize.fromHeard(word, heard)
    if rec then Vocalize.store(q_root, rec, existing) end
    return rec
end

--- Masih says this vocalization is right.
function Vocalize.confirm(q_root, word, vocalized_or_ipa, existing)
    local rec
    if vocalized_or_ipa and vocalized_or_ipa:find("[\216-\219]") then
        rec = Vocalize.guess(vocalized_or_ipa) -- typed with harakat
    elseif vocalized_or_ipa then
        rec = Vocalize.fromHeard(word, vocalized_or_ipa)
    else
        rec = Vocalize.get(q_root, word, existing)
    end
    if not rec then return nil end
    rec = { word = Vocalize.normalize(word), vocalized = rec.vocalized, ipa = rec.ipa, status = "confirmed", source = "Masih" }
    Vocalize.store(q_root, rec, existing)
    return rec
end

--- Every Persian-script word of a text, recorded (guessed unless known). Returns how many are new.
function Vocalize.recordText(q_root, text)
    local existing = Vocalize.load(q_root)
    local n = 0
    text = (text or ""):gsub("،", " "):gsub("؛", " "):gsub("؟", " "):gsub("«", " "):gsub("»", " ")
    for w in text:gmatch("[\216-\219][\128-\191][\216-\219\128-\191\226\128\140]*") do
        local key = Vocalize.normalize(w)
        if #chars(key) >= 2 and not existing[key] then
            Vocalize.get(q_root, w, existing); n = n + 1
        end
    end
    return n
end

return Vocalize
