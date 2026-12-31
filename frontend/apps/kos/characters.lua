-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
All characters there are, as symbols for an icon and as text to copy (functions/characterSet.function).

masih, 2026-12-26: the Holy Cart program is to be extended by the characters of the program Characters in Linux; what is built
well already is not built again. So the names are those of Unicode in Persian, English and Italian, the drawings are Google's
Noto fonts (black and white), the groups are those of GNOME Characters. tools/characters.py makes the two files:

    resources/icons/characters.csv        character,text,group,font    text as in icons.data.csv: FA:…|…,EN:…,IT:…
    resources/icons/uniosCharacters.ttf   the outlines. A character keeps its own Unicode address, so any other system reads it too

A character looks to the icon window like a symbol of Holy Cart: id, name, family, formula, params, and rings, which are read
out of the font when they are asked for.
]]

local Characters = {}

Characters.FILE = "resources/icons/characters.csv"
Characters.FONT = "./resources/icons/uniosCharacters.ttf"
Characters.GROUPS = { "people", "nature", "food", "activities", "travel", "objects", "symbols", "punctuation", "arrows", "bullets",
    "pictures", "currency", "math", "letters" }

local floor, max, min = math.floor, math.max, math.min

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return text
end

---------------------------------------------------------------- pure: finding

--- Text as it is compared: small letters, one form of the Persian letters that keyboards write in two, no half spaces.
function Characters.plain(text)
    return (text:lower():gsub("\217\138", "\219\140"):gsub("\217\131", "\218\169"):gsub("\226\128\140", " "):gsub("\226\128\153", " "):gsub("'", " "))
end

--- { id, char, code, name, words, family } of each line. `language`: the one the name is in, when there is one.
function Characters.parse(csv, language)
    local Meanings = require("apps/kos/iconmeanings")
    local out = {}
    for line in csv:gmatch("[^\n]+") do
        local f = Meanings.fields(line)
        local code = tonumber((f[4] or ""):match("^U%+(%x+)$") or "", 16)
        if code then
            out[#out + 1] = { id = "char-" .. f[4]:sub(3), char = f[1], code = code, family = f[3], cell = f[2],
                name = Meanings.word(f[2], language) or f[4], formula = f[4], params = "Unicode" }
        end
    end
    return out
end

local function words(c)
    if not c.words then c.words = " " .. Characters.plain(c.cell):gsub("%u?%l%l:", " "):gsub("[,|]", " ") .. " " end
    return c.words
end

--- How well a character fits what was typed: 3 it is called so, 2 all words are there, 1 all words begin so, nil it does not.
-- The character itself and its address ("U+2192") fit too.
function Characters.fits(c, query)
    if query == c.char or query:upper() == c.formula then return 3 end
    query = Characters.plain(query):gsub("^%s+", ""):gsub("%s+$", "")
    if query == "" then return nil end
    local all, whole = words(c), true
    if Characters.plain(c.name) == query then return 3 end
    for w in query:gmatch("%S+") do
        if not all:find(" " .. w, 1, true) then return nil end
        if not all:find(" " .. w .. " ", 1, true) then whole = false end
    end
    return whole and 2 or 1
end

--- The places in `list` of what was found, best first, else in the order of the list. What is no character (a symbol of Holy Cart) is left out.
function Characters.search(list, query, family)
    local found, out = { {}, {}, {} }, {}
    for i, c in ipairs(list) do
        if c.char and (not family or c.family == family) then
            local n = (query or "") == "" and 1 or Characters.fits(c, query)
            if n then found[n][#found[n] + 1] = i end
        end
    end
    for n = 3, 1, -1 do for _, i in ipairs(found[n]) do out[#out + 1] = i end end
    return out
end

---------------------------------------------------------------- pure: an outline out of a TrueType file

local function u8(s, at) return s:byte(at + 1) end
local function u16(s, at) local a, b = s:byte(at + 1, at + 2) return a * 256 + b end
local function i16(s, at) local v = u16(s, at) return v > 32767 and v - 65536 or v end
local function u32(s, at) return u16(s, at) * 65536 + u16(s, at + 2) end

--- The contours of a character: { { x, y, on_the_line }, … } each, y upwards; nil when the font has none. Only simple glyphs.
function Characters.contours(ttf, code)
    local at = {}
    for i = 0, u16(ttf, 4) - 1 do at[ttf:sub(13 + i * 16, 16 + i * 16)] = u32(ttf, 12 + i * 16 + 8) end
    local cmap, glyph = at.cmap, nil
    for i = 0, u16(ttf, cmap + 2) - 1 do
        local t = cmap + u32(ttf, cmap + 4 + i * 8 + 4)
        if u16(ttf, t) == 12 then
            for k = 0, u32(ttf, t + 12) - 1 do
                local g = t + 16 + k * 12
                if code >= u32(ttf, g) and code <= u32(ttf, g + 4) then glyph = u32(ttf, g + 8) + code - u32(ttf, g) end
            end
        end
    end
    if not glyph then return nil end
    local long = u16(ttf, at.head + 50) == 1
    local function loca(n) return long and u32(ttf, at.loca + 4 * n) or 2 * u16(ttf, at.loca + 2 * n) end
    local from = at.glyf + loca(glyph)
    if loca(glyph + 1) == loca(glyph) or i16(ttf, from) < 1 then return nil end
    local n, p = i16(ttf, from), from + 10
    local ends = {}
    for i = 1, n do ends[i] = u16(ttf, p) + 1 p = p + 2 end
    p = p + 2 + u16(ttf, p)
    local flags, points = {}, ends[n]
    while #flags < points do
        local f = u8(ttf, p) p = p + 1
        flags[#flags + 1] = f
        if floor(f / 8) % 2 == 1 then for _ = 1, u8(ttf, p) do flags[#flags + 1] = f end p = p + 1 end
    end
    local function row(short, same)
        local out, v = {}, 0
        for i = 1, points do
            local s, e = floor(flags[i] / short) % 2 == 1, floor(flags[i] / same) % 2 == 1
            if s then v = v + (e and 1 or -1) * u8(ttf, p) p = p + 1
            elseif not e then v = v + i16(ttf, p) p = p + 2 end
            out[i] = v
        end
        return out
    end
    local xs, ys = row(2, 16), row(4, 32)
    local out, i = {}, 1
    for k = 1, n do
        local c = {}
        while i <= ends[k] do c[#c + 1] = { xs[i], ys[i], flags[i] % 2 == 1 } i = i + 1 end
        out[k] = c
    end
    return out
end

--- As the rings of a Holy Cart symbol: on a sheet of 100 x 100, in its middle, curves as short lines.
function Characters.rings(contours)
    local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
    local rings = {}
    for _, c in ipairs(contours) do
        local r = {}
        local function add(x, y)
            x1, y1, x2, y2 = min(x1, x), min(y1, y), max(x2, x), max(y2, y)
            r[#r + 1], r[#r + 2] = x, y
        end
        -- between two points off the line lies one on it
        local list = {}
        for i, p in ipairs(c) do
            local q = c[i % #c + 1]
            list[#list + 1] = p
            if not p[3] and not q[3] then list[#list + 1] = { (p[1] + q[1]) / 2, (p[2] + q[2]) / 2, true } end
        end
        local first = 1
        while list[first] and not list[first][3] do first = first + 1 end
        if list[first] and #list > 2 then
            local last = list[first]
            for i = 1, #list do
                local p = list[(first + i - 1) % #list + 1]
                if p[3] then
                    add(p[1], p[2]) last = p
                else
                    local q = list[(first + i) % #list + 1]
                    local steps = max(2, min(10, floor((math.abs(p[1] - last[1]) + math.abs(p[2] - last[2]) + math.abs(q[1] - p[1]) + math.abs(q[2] - p[2])) / 40)))
                    for s = 1, steps - 1 do
                        local t = s / steps
                        add((1 - t) ^ 2 * last[1] + 2 * t * (1 - t) * p[1] + t * t * q[1], (1 - t) ^ 2 * last[2] + 2 * t * (1 - t) * p[2] + t * t * q[2])
                    end
                end
            end
            rings[#rings + 1] = r
        end
    end
    local scale = 92 / max(x2 - x1, y2 - y1, 1)
    for _, r in ipairs(rings) do
        for i = 1, #r, 2 do
            r[i] = floor((50 + (r[i] - (x1 + x2) / 2) * scale) * 100 + 0.5) / 100
            r[i + 1] = floor((50 - (r[i + 1] - (y1 + y2) / 2) * scale) * 100 + 0.5) / 100
        end
    end
    return rings
end

---------------------------------------------------------------- on the device

local list, ttf
--- Every character, or an empty list when the file is not there.
function Characters.list()
    if not list then
        local language = G_reader_settings and G_reader_settings:readSetting("language") or "en"
        list = Characters.parse(read(Characters.FILE) or "", language)
        local lazy = { __index = function(c, key)
            if key ~= "rings" then return nil end
            ttf = ttf or read(Characters.FONT) or false
            local contours = ttf and Characters.contours(ttf, c.code)
            local rings = contours and Characters.rings(contours) or {}
            rawset(c, "rings", rings)
            return rings
        end }
        for _, c in ipairs(list) do setmetatable(c, lazy) end
    end
    return list
end
function Characters.free() list, ttf = nil, nil end

return Characters
