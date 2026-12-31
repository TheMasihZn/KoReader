-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Search that still finds things when you typed with the wrong keyboard layout.

"سثشقزا" (search typed on a Persian keyboard) finds "search"; "ؤشقی" (card on an Arabic
keyboard) finds "card"; "lhvdk" finds "ماری"... Every query is also read through each known
layout: the standard Persian (ISIRI 9147) and Arabic (101) layouts by key position, and the
fork's own on-screen layouts (ui/data/keyboardlayouts: fa, ar, qk, thumb) paired key by key
with the English one. Arabic letters are folded to Persian (ي ى→ی, ك→ک, ة→ه, أ إ ٱ→ا),
diacritics, tatweel and ZWNJ are dropped, Latin is lower-cased.

    LayoutMap.fold(s)                 -> folded text (used on both the query and what is searched)
    LayoutMap.variants(query)         -> { folded query, then each distinct re-reading }
    LayoutMap.find(haystack, variants)-> position, variant index (1 = as typed), or nil
    LayoutMap.contains(haystack, query)
]]

local LayoutMap = {}

local function chars(s)
    local t = {}
    for c in (s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do t[#t + 1] = c end
    return t
end

-- Physical key positions: QWERTY row letters, then the same keys on each layout.
local QWERTY = "qwertyuiop[]asdfghjkl;'zxcvbnm,./"
local PHYSICAL = {
    -- Persian standard ISIRI 9147 (Windows "Persian (Standard)", Gboard, Samsung)
    fa_isiri = "ضصثقفغعهخحجچشسیبلاتنمکگظطزرذدپو./",
    -- Arabic (101): old Persian keyboards and Arabic users
    ar_101   = "ضصثقفغعهخحجدشسيبلاتنمكطئءؤرﻻىةوزظ",
}

-- Arabic -> Persian letter folding, and marks that never matter for matching.
local FOLD = {
    ["ي"] = "ی", ["ى"] = "ی", ["ئ"] = "ی", ["ك"] = "ک", ["ة"] = "ه", ["ۀ"] = "ه",
    ["أ"] = "ا", ["إ"] = "ا", ["ٱ"] = "ا", ["ﻻ"] = "لا", ["ؤ"] = "و",
    ["٠"] = "0", ["١"] = "1", ["٢"] = "2", ["٣"] = "3", ["٤"] = "4",
    ["٥"] = "5", ["٦"] = "6", ["٧"] = "7", ["٨"] = "8", ["٩"] = "9",
    ["۰"] = "0", ["۱"] = "1", ["۲"] = "2", ["۳"] = "3", ["۴"] = "4",
    ["۵"] = "5", ["۶"] = "6", ["۷"] = "7", ["۸"] = "8", ["۹"] = "9",
}
local DROP = {
    ["\u{200C}"] = true, ["\u{200D}"] = true, ["ـ"] = true, -- ZWNJ, ZWJ, tatweel
}
for _, mark in ipairs({ "\u{064B}", "\u{064C}", "\u{064D}", "\u{064E}", "\u{064F}", "\u{0650}",
    "\u{0651}", "\u{0652}", "\u{0670}" }) do DROP[mark] = true end -- harakat, superscript alef

function LayoutMap.fold(s)
    local out = {}
    for _, c in ipairs(chars(s)) do
        if not DROP[c] then out[#out + 1] = FOLD[c] or c end
    end
    return (table.concat(out):lower())
end

-- maps[i] = { [from_char] = to_char } ; built once
local maps

local function addPair(map, a, b)
    if a and b and a ~= b and a ~= "" and b ~= "" and map[a] == nil then map[a] = b end
end

--- Both directions between QWERTY and one layout string (same key order).
local function physicalMaps(layout)
    local q, l = chars(QWERTY), chars(layout)
    local to, from = {}, {}
    for i = 1, math.min(#q, #l) do
        -- the Persian/Arabic side is matched folded, so key it folded too
        local lf = LayoutMap.fold(l[i])
        addPair(to, q[i], lf)
        addPair(from, lf, q[i])
        addPair(from, l[i], q[i])
    end
    return to, from
end

-- a letter: ASCII a-z, or Arabic-script (U+0600..U+06FF); symbols, digits, emoji are not remapped
local function isLetter(c)
    return c:match("^%a$") ~= nil or c:match("^[\216-\219][\128-\191]$") ~= nil
end

local function keyLabel(k)
    if type(k) == "table" then k = k[1] end
    if type(k) == "table" then k = k[1] or k.label end
    if type(k) == "string" and #chars(k) == 1 then return k end
end

--- Pairs the first layer of two KOReader on-screen layouts key by key (row, column).
local function screenMaps(base, other)
    local to, from = {}, {}
    for r, row in ipairs(base.keys or {}) do
        local orow = other.keys and other.keys[r]
        if type(row) == "table" and type(orow) == "table" then
            for c, key in ipairs(row) do
                local a, b = keyLabel(key), keyLabel(orow[c])
                if a and b then
                    local al, bf = a:lower(), LayoutMap.fold(b)
                    if isLetter(al) and isLetter(bf) then
                        addPair(to, al, bf)
                        addPair(from, bf, al)
                    end
                end
            end
        end
    end
    return to, from
end

local function loadLayout(name)
    local ok, t = pcall(dofile, "frontend/ui/data/keyboardlayouts/" .. name .. "_keyboard.lua")
    if ok and type(t) == "table" then return t end
end

local function buildMaps()
    local list = {}
    for _, name in ipairs({ "fa_isiri", "ar_101" }) do
        local to, from = physicalMaps(PHYSICAL[name])
        list[#list + 1] = to
        list[#list + 1] = from
    end
    local en = loadLayout("en")
    if en then
        for _, name in ipairs({ "fa", "ar", "qk", "thumb" }) do
            local other = loadLayout(name)
            if other then
                local to, from = screenMaps(en, other)
                if next(to) then list[#list + 1] = to end
                if next(from) then list[#list + 1] = from end
            end
        end
    end
    return list
end

--- For tests and for a changed qk layout: forget the cached tables.
function LayoutMap.reset() maps = nil end

local function remap(text, map)
    local out, changed = {}, false
    for _, c in ipairs(chars(text)) do
        local m = map[c]
        if m then out[#out + 1] = m; changed = true else out[#out + 1] = c end
    end
    return changed and table.concat(out) or nil
end

function LayoutMap.variants(query)
    maps = maps or buildMaps()
    local q = LayoutMap.fold(query)
    local list, seen = { q }, { [q] = true }
    if q == "" then return list end
    for _, map in ipairs(maps) do
        local v = remap(q, map)
        if v then
            v = LayoutMap.fold(v)
            if not seen[v] then seen[v] = true; list[#list + 1] = v end
        end
    end
    -- by sound: the query re-rendered in every script of the sound-aligned keyboards (phonemekeys.lua)
    local ok, PK = pcall(require, "apps/kos/phonemekeys")
    if ok and PK then
        for _, from in ipairs({ "en", "fa" }) do
            for _, v in pairs(PK.allRenderings(q, from)) do
                v = LayoutMap.fold(v)
                if v ~= "" and not seen[v] then seen[v] = true; list[#list + 1] = v end
            end
        end
    end
    return list
end

--- First variant (as typed first) found in haystack: position and variant index.
function LayoutMap.find(haystack, variants)
    local hay = LayoutMap.fold(haystack)
    for i, v in ipairs(variants) do
        if v ~= "" then
            local at = hay:find(v, 1, true)
            if at then return at, i end
        end
    end
end

function LayoutMap.contains(haystack, query)
    return haystack ~= nil and LayoutMap.find(haystack, LayoutMap.variants(query)) ~= nil
end

return LayoutMap
