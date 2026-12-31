-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
WordForms: one meaning, several forms (masih 2026-12-27). A word typed on the keyboard may stand as itself or as another
form of the same meaning: an emoji first, and any form masih defines (a snippet, code, a code block …).

Kinds of forms, looked up in this order:
    own     Q/keyboard/forms.tsv, masih's own:  word<TAB>form[<TAB>kind]   (\n in a form is a new line)
            One own form for a word is sure: it replaces the word.
    emoji   apps/kos/emoji/<lang>.tsv, made by tools/emojiIndex.py from Unicode CLDR annotations:
            word<TAB>emoji emoji …<TAB>sure

What the keyboard does with them (virtualkeyboard.lua):
  * after each word, its forms stand next to the word suggestions; a tap puts the form in the word's place;
  * a word with one sure form is replaced by it when the word ends with a space or , ! ? ، ؟ (setting keyboard_word_replace;
    keyboard_word_forms switches all of it off),
    never in passwords, the terminal, monospace (code) fields, nor after / @ # _ . : \ (paths, mails, tags, code);
    the word is the first suggestion then, a tap brings it back and that word is no longer replaced;
  * Backspace deletes a whole emoji, also one of several characters (skin tone, family, flag, keycap);
  * an eye (👁) in the suggestion row switches the whole text between the forms and the words they stand for, like the
    eye of a password field. What is sent is what is shown.
]]
local WordForms = {}

WordForms.LANGS = { en = true, fa = true, it = true, de = true }
WordForms.MAX = 3 -- forms shown next to the word suggestions

---------------------------------------------------------------- pure

--- The code points of a UTF-8 string, as strings.
function WordForms.chars(s)
    local out = {}
    for c in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
    return out
end

local function cp(c)
    local b1, b2, b3, b4 = c:byte(1, 4)
    if not b1 then return 0 end
    if b1 < 0x80 then return b1 end
    if b1 < 0xE0 then return (b1 - 0xC0) * 64 + (b2 - 0x80) end
    if b1 < 0xF0 then return ((b1 - 0xE0) * 64 + (b2 - 0x80)) * 64 + (b3 - 0x80) end
    return (((b1 - 0xF0) * 64 + (b2 - 0x80)) * 64 + (b3 - 0x80)) * 64 + (b4 - 0x80)
end
WordForms.codepoint = cp

local function isPictographic(n)
    return (n >= 0x1F000 and n <= 0x1FAFF) or (n >= 0x2600 and n <= 0x27BF) or (n >= 0x2300 and n <= 0x23FF)
        or (n >= 0x2B00 and n <= 0x2BFF) or n == 0x00A9 or n == 0x00AE or n == 0x203C or n == 0x2049
        or (n >= 0x2190 and n <= 0x21FF) or (n >= 0x3030 and n <= 0x303D) or n == 0x3297 or n == 0x3299
end
local function isJoining(n) -- parts that belong to the character before them
    return n == 0xFE0F or n == 0xFE0E or n == 0x20E3 or (n >= 0x1F3FB and n <= 0x1F3FF) or (n >= 0xE0020 and n <= 0xE007F)
end
local function isRegional(n) return n >= 0x1F1E6 and n <= 0x1F1FF end

--- How many code points before position i (charlist[i-1] backwards) make one emoji; 1 when it is no emoji.
-- ZWJ sequences (👨‍👩‍👧), skin tones, variation selectors, keycaps (1️⃣), flags (🇮🇹) and tag flags count as one.
function WordForms.lastCluster(charlist, i)
    i = i or #charlist + 1
    local j = i - 1
    if j < 1 then return 0 end
    local function at(k) return charlist[k] and cp(charlist[k]) or -1 end
    local n = at(j)
    local start = j
    -- joining parts at the end
    while start > 1 and isJoining(at(start)) do start = start - 1 end
    local base = at(start)
    if isRegional(base) then
        -- flags are pairs of regional indicators: count the run, keep the last pair
        local run, k = 0, start
        while k >= 1 and isRegional(at(k)) do run = run + 1 k = k - 1 end
        if run % 2 == 0 then start = start - 1 end
        return j - start + 1
    end
    if not isPictographic(base) and not (isJoining(n) and base >= 0x23 and base <= 0x39) then return 1 end
    -- earlier parts joined by ZWJ
    while start > 2 and at(start - 1) == 0x200D do
        local k = start - 2
        while k > 1 and isJoining(at(k)) do k = k - 1 end
        if not isPictographic(at(k)) then break end
        start = k
    end
    return j - start + 1
end

--- May a word ending here be replaced? before = the character just before the word, ender = the key that ends it.
local NO_BEFORE = { ["/"] = true, ["@"] = true, ["#"] = true, ["_"] = true, ["."] = true, [":"] = true, ["\\"] = true,
    ["-"] = true, ["$"] = true, ["%"] = true, ["&"] = true, ["="] = true, ["<"] = true, ["`"] = true, ["~"] = true }
local ENDERS = { [" "] = true, ["\n"] = true, [","] = true, ["!"] = true, ["?"] = true, ["،"] = true, ["؟"] = true }
function WordForms.mayReplace(before, ender)
    if not ENDERS[ender or ""] then return false end
    if before and NO_BEFORE[before] then return false end
    return true
end

function WordForms.norm(lang, w)
    w = tostring(w or "")
    if lang == "fa" then w = w:gsub("ي", "ی"):gsub("ك", "ک"):gsub("ى", "ی") end
    return w:lower()
end

--- Parses an emoji list: word -> { forms = {…}, sure = form or nil }.
function WordForms.parseEmoji(text)
    local map = {}
    for line in tostring(text or ""):gmatch("[^\n]+") do
        if line:sub(1, 1) ~= "#" then
            local w, list, sure = line:match("^([^\t]+)\t([^\t]*)\t?([^\t]*)$")
            if w then
                local forms = {}
                for e in list:gmatch("%S+") do forms[#forms + 1] = { form = e, kind = "emoji" } end
                map[w] = { forms = forms, sure = sure ~= "" and sure or nil }
            end
        end
    end
    return map
end

--- Parses masih's own forms: word -> { forms = {…}, sure = form when it is the only one }.
function WordForms.parseOwn(text)
    local map = {}
    for line in tostring(text or ""):gmatch("[^\n]+") do
        if line:sub(1, 1) ~= "#" then
            local w, form, kind = line:match("^([^\t]+)\t([^\t]+)\t?([^\t]*)$")
            if w then
                w = w:lower()
                form = form:gsub("\\n", "\n")
                local e = map[w] or { forms = {} }
                table.insert(e.forms, { form = form, kind = kind ~= "" and kind or "own" })
                e.sure = #e.forms == 1 and form or nil
                map[w] = e
            end
        end
    end
    return map
end

--- The forms of a word from the maps (own first), at most n; and the sure one, if any.
-- keep = words masih brought back once: suggested, never replaced again.
function WordForms.find(maps, lang, word, n, keep)
    local w = WordForms.norm(lang, word)
    local out, seen, sure = {}, {}, nil
    for _, map in ipairs(maps) do
        local e = map[w]
        if e then
            if not sure and e.sure then sure = e.sure end
            for _, f in ipairs(e.forms) do
                if not seen[f.form] and #out < (n or WordForms.MAX) then seen[f.form] = true out[#out + 1] = f end
            end
        end
    end
    if keep and keep[w] then sure = nil end
    if sure and not seen[sure] then
        table.insert(out, 1, { form = sure })
        if #out > (n or WordForms.MAX) then table.remove(out) end
    end
    return out, sure
end

--- Switches a text between forms and words. charlist = the text's characters, cursor = index of the cursor,
-- swaps = list of { word =, form = } in the order they were made, to_words = true shows the words.
-- Each swap is looked for after the previous one, so the same emoji typed by hand earlier stays as it is.
-- Returns the new charlist and cursor; swaps no longer found are left out of the returned list.
function WordForms.swap(charlist, cursor, swaps, to_words)
    local out, kept = {}, {}
    local i = 1
    local n = #charlist
    local new_cursor = cursor
    for _, s in ipairs(swaps) do
        local from = WordForms.chars(to_words and s.form or s.word)
        local to = WordForms.chars(to_words and s.word or s.form)
        -- look for `from` at or after i
        local found
        for k = i, n - #from + 1 do
            local ok = true
            for m = 1, #from do if charlist[k + m - 1] ~= from[m] then ok = false break end end
            if ok then found = k break end
        end
        if found then
            for k = i, found - 1 do out[#out + 1] = charlist[k] end
            for _, c in ipairs(to) do out[#out + 1] = c end
            if cursor > found then -- the cursor after the swapped part moves by the difference
                if cursor >= found + #from then new_cursor = new_cursor + #to - #from
                else new_cursor = new_cursor + (found + #to - cursor) end
            end
            i = found + #from
            kept[#kept + 1] = s
        end
    end
    for k = i, n do out[#out + 1] = charlist[k] end
    return out, new_cursor, kept
end

---------------------------------------------------------------- data

local cache = {}

local function readFile(path)
    local f = path and io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function here()
    local src = debug.getinfo(1, "S").source:gsub("^@", "")
    return src:match("^(.*)/[^/]*$") or "."
end

local function qRoot()
    return require("apps/kos/qfractal").here()
end

function WordForms.ownFile() return qRoot() .. "/keyboard/forms.tsv" end

--- The maps for a keyboard layout ("en", "fa_IR" …), own forms first.
function WordForms.maps(layout)
    local lang = tostring(layout or ""):sub(1, 2)
    if not WordForms.LANGS[lang] then return nil, lang end
    if not cache[lang] then
        cache[lang] = WordForms.parseEmoji(readFile(here() .. "/emoji/" .. lang .. ".tsv") or "")
    end
    local own_path = WordForms.ownFile()
    local lfs_ok, lfs = pcall(require, "libs/libkoreader-lfs")
    local mtime = lfs_ok and lfs.attributes(own_path, "modification") or nil
    if cache.own_mtime ~= mtime then
        cache.own = WordForms.parseOwn(readFile(own_path) or "")
        cache.own_mtime = mtime
    end
    return { cache.own or {}, cache[lang] }, lang
end

--- Words masih brought back: never replaced again (suggested still). Q/keyboard/forms-keep.txt, one word a line,
-- shared with the phone keyboard.
function WordForms.keepFile() return qRoot() .. "/keyboard/forms-keep.txt" end

function WordForms.keepList()
    local keep = {}
    for w in (readFile(WordForms.keepFile()) or ""):gmatch("[^\n]+") do keep[w:match("^%s*(.-)%s*$")] = true end
    return keep
end

function WordForms.keepWord(lang, word)
    local path = WordForms.keepFile()
    local dir = path:match("^(.*)/[^/]*$")
    local lfs_ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if lfs_ok and dir and lfs.attributes(dir, "mode") ~= "directory" then lfs.mkdir(dir) end
    local f = io.open(path, "ab")
    if f then f:write(WordForms.norm(lang, word), "\n") f:close() end
end

function WordForms.suggestOn()
    return not (G_reader_settings and G_reader_settings:isFalse("keyboard_word_forms"))
end

function WordForms.replaceOn()
    return WordForms.suggestOn() and not (G_reader_settings and G_reader_settings:isFalse("keyboard_word_replace"))
end

return WordForms
