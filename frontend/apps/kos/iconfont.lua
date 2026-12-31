-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
All icons as one font: every icon is a character with an address that never changes (functions/iconFont.function).

masih, 2026-12-26: "the fonts Windows had, with left and right and so on: I want the icons to exist as such a font pack in
the end; mind icons.data.csv for it, and a pipeline that finds by itself whatever is added to the system as an icon, adds
it to the font and gives it its address there."

    IconFont.char("play")            the character: put it in any text of UniOS, it is drawn as the icon
    IconFont.address("play")         "U+100123"
    IconFont.sync()                  finds new and changed icons and builds the font again (by itself: at the start, after
                                     an icon was drawn or a program added)

Names: "play" is the menu icon kos.menu.play.svg (the names of icons.data.csv); a program is kos.app.<id>, a part of the
windows kos.win.<name>, an icon of KOReader koreader.<name>, one of the 302 symbols of Holy Cart symbol.<its id>.

Two fonts, one table of addresses each:
    resources/icons/uniosIcons.ttf        everything UniOS brings. Addresses U+100000 … in apps/kos/icons.data.csv, column 4.
                                          Made by tools/iconFont.lua, which also gives new icons their address.
    <data folder>/icons/uniosIcons-N.ttf  made on the device: icons drawn by the user, brought by programs or modules.
                                          Addresses U+102000 … in <data folder>/icons/icons.csv, the same on all devices of
                                          a person (apps/kos/iconshare.lua). An icon that replaces a built-in one keeps the
                                          built-in address, and is seen everywhere instead of it.
The words have their characters in the device's own font too: word.<word>, addresses in <data folder>/icons/words.csv. A word
that is typed for the first time is in the font a few seconds later, and every text can show it (apps/kos/wordicons.lua).
A third one, resources/icons/uniosCharacters.ttf, has the characters of Unicode at their own addresses (apps/kos/characters.lua).
Private Use Plane 16 is used, so no address is one of a letter, nor of the symbol fonts KOReader has.

An icon is drawn large in black, its outline is followed, and the outline becomes the glyph; so every picture works, also
one with strokes, tiles or colours (what is dark is ink).
]]

local IconFont = {}

IconFont.FIRST, IconFont.LAST = 0x100000, 0x101FFF -- built in; the user's own: apps/kos/iconshare.lua
IconFont.OWN, IconFont.OWN_LAST = 0x10F000, 0x10FFFD -- the user's own until UniOS 83.3; they keep their address
IconFont.EM = 2048
IconFont.FILE = "./resources/icons/uniosIcons.ttf"
IconFont.BUILT_IN = "resources/icons/mdlight"
local LOW = 410 -- how far the icon goes below the line of the letters: it stands in the middle of a line of text

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

---------------------------------------------------------------- pure: addresses

function IconFont.nameOf(file)
    local base = file:match("[^/]+$"):gsub("%.svg$", ""):gsub("%.png$", "")
    return base:match("^kos%.menu%.(.+)$") or base:match("^kos%.") and base or "koreader." .. base
end

function IconFont.utf8(code)
    if code < 0x80 then return string.char(code) end
    if code < 0x800 then return string.char(0xC0 + floor(code / 64), 0x80 + code % 64) end
    if code < 0x10000 then return string.char(0xE0 + floor(code / 4096), 0x80 + floor(code / 64) % 64, 0x80 + code % 64) end
    return string.char(0xF0 + floor(code / 262144), 0x80 + floor(code / 4096) % 64, 0x80 + floor(code / 64) % 64, 0x80 + code % 64)
end

function IconFont.text(code) return ("U+%04X"):format(code) end
function IconFont.code(text) return tonumber(tostring(text or ""):match("^U%+(%x+)$") or "", 16) end

--- name -> code, of a table with the columns icon, text, embedding, font.
function IconFont.addresses(csv)
    local fields, out = require("apps/kos/iconmeanings").fields, {}
    for line in csv:gmatch("[^\r\n]+") do
        local f = fields(line)
        local code = IconFont.code(f[4])
        if code and not out[f[1]] then out[f[1]] = code end
    end
    return out
end

local function quoted(s) return s:find('[",]') and '"' .. s:gsub('"', '""') .. '"' or s end

--- What a new icon is called until someone writes better words: kos.app.newOne is "new one".
function IconFont.wordOf(name)
    return (name:gsub("^kos%.%a+%.", ""):gsub("^%a+%.", ""):gsub("(%l)(%u)", "%1 %2"):gsub("[%._,|\"]+", " "):lower())
end

--- The table with an address for every name of `names`. Given ones stay as they are and are never given again, also when
-- the icon is gone. A new icon gets a row at the end, with its own name as the English word until someone writes better ones.
-- Returns the table and how many are new. first: the first address, or a function(name, set of taken ones) that gives one.
function IconFont.assign(csv, names, first)
    local Meanings = require("apps/kos/iconmeanings")
    local given = IconFont.addresses(csv)
    local nextone, new, taken = first, 0, {}
    for _, code in pairs(given) do
        taken[code] = true
        if type(first) == "number" and code >= first then nextone = max(nextone, code + 1) end
    end
    local sorted = {}
    for _, name in ipairs(names) do sorted[#sorted + 1] = name end
    table.sort(sorted)
    for _, name in ipairs(sorted) do
        if not given[name] then
            new = new + 1
            if type(first) == "function" then given[name] = first(name, taken) taken[given[name]] = true
            else given[name], nextone = nextone, nextone + 1 end
        end
    end
    local out, seen = { "icon,text,embedding,font" }, {}
    for line in csv:gmatch("[^\r\n]+") do
        local f = Meanings.fields(line)
        if f[1] ~= "" and not (f[1] == "icon" and f[2] == "text") then
            seen[f[1]] = true
            out[#out + 1] = table.concat({ quoted(f[1]), quoted(f[2] or ""), quoted(f[3] or ""), given[f[1]] and IconFont.text(given[f[1]]) or "" }, ",")
        end
    end
    for _, name in ipairs(sorted) do
        if not seen[name] then
            out[#out + 1] = table.concat({ quoted(name), "EN:" .. IconFont.wordOf(name), "", IconFont.text(given[name]) }, ",")
            seen[name] = true
        end
    end
    return table.concat(out, "\n") .. "\n", new
end

--- The table with this address for an icon that is in it already; a new one gets its row from assign, which asks first here.
function IconFont.place(csv, name, code)
    local Meanings = require("apps/kos/iconmeanings")
    local out, found = {}, false
    for line in csv:gmatch("[^\r\n]+") do
        local f = Meanings.fields(line)
        if f[1] == name then
            found = true
            line = table.concat({ quoted(f[1]), quoted(f[2] or ""), quoted(f[3] or ""), IconFont.text(code) }, ",")
        end
        out[#out + 1] = line
    end
    if not found then out[#out + 1] = quoted(name) .. ",EN:" .. IconFont.wordOf(name) .. ",," .. IconFont.text(code) end
    return table.concat(out, "\n") .. "\n"
end

---------------------------------------------------------------- pure: from a picture to an outline

--- How much ink each pixel has, 0 … 1, from its lightness (0 … 1) and opacity (0 … 1), both rows of w * h.
-- One colour: all of it is ink. Several: the darkest is ink and the lightest paper, so a white sign on a black tile is a hole in it.
-- An even grey area (the edge of a page) is ink too; the grey of a smooth edge is not even.
function IconFont.ink(light, opaque, w, h)
    local n = w * h
    local lo, hi = 1, 0
    for i = 0, n - 1 do
        if opaque[i] > 0.9 then lo, hi = min(lo, light[i]), max(hi, light[i]) end
    end
    local out, several = {}, hi - lo >= 0.4
    local grey = hi - 0.25 * (hi - lo)
    local function even(i, step)
        local a, b = i - 2 * step, i + 2 * step
        return a >= 0 and b < n and opaque[a] > 0.9 and opaque[b] > 0.9 and abs(light[a] - light[i]) < 0.02 and abs(light[b] - light[i]) < 0.02
    end
    for i = 0, n - 1 do
        local l = light[i]
        out[i] = (not several or l < grey and l > lo and (even(i, 1) or even(i, w) or even(i, w + 1) or even(i, w - 1))) and opaque[i]
            or opaque[i] * max(0, min(1, (hi - l) / (hi - lo)))
    end
    return out
end

-- which side of a cell leads to which, with the ink on the right hand (sides: 1 above, 2 right, 3 below, 4 left)
local WAYS = {
    [1] = { 4, 3 }, [2] = { 3, 2 }, [3] = { 4, 2 }, [4] = { 2, 1 }, [5] = { 2, 1, 4, 3 }, [6] = { 3, 1 }, [7] = { 4, 1 },
    [8] = { 1, 4 }, [9] = { 1, 3 }, [10] = { 1, 4, 3, 2 }, [11] = { 1, 2 }, [12] = { 2, 4 }, [13] = { 2, 3 }, [14] = { 3, 4 },
}

--- Follows the line where the ink is half (marching squares). Returns closed rings { x1, y1, x2, y2, … } in pixels.
function IconFont.outline(ink, w, h)
    local function at(x, y) return x >= 0 and y >= 0 and x < w and y < h and ink[y * w + x] or 0 end
    local W = w + 2
    local follow, px, py, order = {}, {}, {}, {}
    local function cross(a, b) return (0.5 - a) / (b - a) end
    for y = -1, h - 1 do
        local a, d = 0, 0
        for x = -1, w - 1 do
            local b, c = at(x + 1, y), at(x + 1, y + 1)
            local kind = (a >= 0.5 and 8 or 0) + (b >= 0.5 and 4 or 0) + (c >= 0.5 and 2 or 0) + (d >= 0.5 and 1 or 0)
            local ways = WAYS[kind]
            if ways then
                local cell = ((y + 1) * W + x + 1) * 2
                local side = { cell, cell + 3, cell + W * 2, cell + 1 }
                for i = 1, #ways, 2 do
                    local from, to = side[ways[i]], side[ways[i + 1]]
                    follow[from] = to
                    order[#order + 1] = from
                    local s, X, Y = ways[i], nil, nil
                    if s == 1 then X, Y = x + cross(a, b), y
                    elseif s == 2 then X, Y = x + 1, y + cross(b, c)
                    elseif s == 3 then X, Y = x + cross(d, c), y + 1
                    else X, Y = x, y + cross(a, d) end
                    px[from], py[from] = X + 0.5, Y + 0.5
                end
            end
            a, d = b, c
        end
    end
    local rings = {}
    for _, start in ipairs(order) do
        if follow[start] then
            local ring, k = {}, start
            repeat
                ring[#ring + 1], ring[#ring + 2] = px[k], py[k]
                k, follow[k] = follow[k], nil
            until not k or k == start
            rings[#rings + 1] = ring
        end
    end
    return rings
end

--- Leaves out the points that a straight line passes nearer than `off` (Douglas and Peucker).
function IconFont.simplify(ring, off)
    local n = #ring / 2
    if n < 4 then return ring end
    -- two points far from each other begin
    local far, most = 1, -1
    for i = 1, n - 1 do
        local d = (ring[2 * i + 1] - ring[1]) ^ 2 + (ring[2 * i + 2] - ring[2]) ^ 2
        if d > most then far, most = i, d end
    end
    local keep = { [0] = true, [far] = true }
    local function point(i) i = i % n return ring[2 * i + 1], ring[2 * i + 2] end
    local todo = { { 0, far }, { far, n } }
    while #todo > 0 do
        local t = table.remove(todo)
        local ax, ay = point(t[1])
        local bx, by = point(t[2])
        local dx, dy = bx - ax, by - ay
        local len = math.sqrt(dx * dx + dy * dy)
        local worst, where = off, nil
        for i = t[1] + 1, t[2] - 1 do
            local x, y = point(i)
            local d = len > 0 and abs((x - ax) * dy - (y - ay) * dx) / len or math.sqrt((x - ax) ^ 2 + (y - ay) ^ 2)
            if d > worst then worst, where = d, i end
        end
        if where then
            keep[where] = true
            todo[#todo + 1], todo[#todo + 2] = { t[1], where }, { where, t[2] }
        end
    end
    local out = {}
    for i = 0, n - 1 do if keep[i] then out[#out + 1], out[#out + 2] = point(i) end end
    return out
end

--- The rings of a picture of w x h pixels as a glyph: whole numbers, y upwards, 2048 to the em.
function IconFont.glyph(ink, w, h)
    local scale = IconFont.EM / max(w, h)
    local left, up = floor((max(w, h) - w) / 2 * scale), floor((max(w, h) - h) / 2 * scale)
    local out = {}
    for _, ring in ipairs(IconFont.outline(ink, w, h)) do
        local r, points = IconFont.simplify(ring, 0.12 * max(w, h) / 512), {}
        for i = 1, #r, 2 do
            local x, y = left + floor(r[i] * scale + 0.5), IconFont.EM - LOW - up - floor(r[i + 1] * scale + 0.5)
            if x ~= points[#points - 1] or y ~= points[#points] then points[#points + 1], points[#points + 2] = x, y end
        end
        if #points > 6 and points[1] == points[#points - 1] and points[2] == points[#points] then points[#points], points[#points - 1] = nil, nil end
        -- a sliver between two colours is nothing one drew
        local area, round, n = 0, 0, #points
        for i = 1, n, 2 do
            local x, y, nx, ny = points[i], points[i + 1], points[(i + 1) % n + 1], points[(i + 2) % n + 1]
            area, round = area + x * ny - nx * y, round + math.sqrt((nx - x) ^ 2 + (ny - y) ^ 2)
        end
        if n >= 6 and abs(area) / round > IconFont.EM / 512 then out[#out + 1] = points end
    end
    return out
end

--- A symbol of Holy Cart as a glyph: its rings are outlines already, on a sheet of 100 x 100.
function IconFont.symbol(rings)
    local out, scale = {}, IconFont.EM * 0.92 / 100
    local edge = IconFont.EM * 0.04
    for k, ring in ipairs(rings) do
        local r = {}
        for i = 1, #ring, 2 do
            local x, y = floor(edge + ring[i] * scale + 0.5), floor(IconFont.EM - LOW - edge - ring[i + 1] * scale + 0.5)
            if x ~= r[#r - 1] or y ~= r[#r] then r[#r + 1], r[#r + 2] = x, y end
        end
        out[k] = r
    end
    return out
end

---------------------------------------------------------------- pure: the font file (TrueType)

local char, concat = string.char, table.concat
local function u8(v) return char(v % 256) end
local function u16(v) v = v % 65536 return char(floor(v / 256), v % 256) end
local function u32(v) return u16(floor(v / 65536)) .. u16(v) end

local function sum32(data)
    local s = 0
    data = data .. ("\0"):rep(-#data % 4)
    for i = 1, #data, 4 do
        local a, b, c, d = data:byte(i, i + 3)
        s = (s + ((a * 256 + b) * 256 + c) * 256 + d) % 4294967296
    end
    return s
end

local function glyphData(rings)
    if #rings == 0 then return "", 0, 0, 0, 0, 0, 0 end
    local x0, y0, x1, y1, count = 32767, 32767, -32768, -32768, 0
    local ends, flags, xs, ys = {}, {}, {}, {}
    local lx, ly = 0, 0
    for _, r in ipairs(rings) do
        for i = 1, #r, 2 do
            local x, y = r[i], r[i + 1]
            x0, y0, x1, y1, count = min(x0, x), min(y0, y), max(x1, x), max(y1, y), count + 1
            local dx, dy, flag = x - lx, y - ly, 1
            if dx == 0 then flag = flag + 16
            elseif abs(dx) < 256 then flag = flag + 2 + (dx > 0 and 16 or 0) xs[#xs + 1] = u8(abs(dx))
            else xs[#xs + 1] = u16(dx) end
            if dy == 0 then flag = flag + 32
            elseif abs(dy) < 256 then flag = flag + 4 + (dy > 0 and 32 or 0) ys[#ys + 1] = u8(abs(dy))
            else ys[#ys + 1] = u16(dy) end
            flags[#flags + 1] = char(flag)
            lx, ly = x, y
        end
        ends[#ends + 1] = u16(count - 1)
    end
    local data = u16(#rings) .. u16(x0) .. u16(y0) .. u16(x1) .. u16(y1) .. concat(ends) .. u16(0) .. concat(flags) .. concat(xs) .. concat(ys)
    return data .. ("\0"):rep(-#data % 4), count, x0, y0, x1, y1, #rings
end

IconFont.glyphData = glyphData

--- A TrueType file of its tables, { [tag] = data }: the places, the sums, and the sum of all in head.
function IconFont.file(tables)
    local order = {}
    for tag in pairs(tables) do order[#order + 1] = tag end
    table.sort(order)
    local n, power, steps = #order, 1, 0
    while power * 2 <= n do power, steps = power * 2, steps + 1 end
    local head, body, offset = { u32(0x10000), u16(n), u16(power * 16), u16(steps), u16((n - power) * 16) }, {}, 12 + 16 * n
    local headAt
    for _, tag in ipairs(order) do
        local data = tables[tag]
        if tag == "head" then headAt = offset end
        head[#head + 1] = tag .. u32(sum32(data)) .. u32(offset) .. u32(#data)
        data = data .. ("\0"):rep(-#data % 4)
        body[#body + 1], offset = data, offset + #data
    end
    local file = concat(head) .. concat(body)
    local fix = (0xB1B0AFBA - sum32(file)) % 4294967296
    return file:sub(1, headAt + 8) .. u32(fix) .. file:sub(headAt + 13)
end

--- A TrueType file. glyphs: { { code =, name =, rings = }, … }; family: its name; version: a number such as 1.2
function IconFont.ttf(glyphs, family, version)
    local EM = IconFont.EM
    local list = {}
    for _, g in ipairs(glyphs) do list[#list + 1] = g end
    table.sort(list, function(a, b) return a.code < b.code end)
    table.insert(list, 1, { code = 32, name = "space", rings = {} })
    table.insert(list, 1, { name = ".notdef", rings = { { 200, 0, 200, 1400, 1200, 1400, 1200, 0 }, { 300, 100, 1100, 100, 1100, 1300, 300, 1300 } } })

    local glyf, loca, hmtx, at = {}, { u32(0) }, {}, 0
    local x0, y0, x1, y1, points, contours = 0, 0, 0, 0, 0, 0
    for i, g in ipairs(list) do
        local data, count, a, b, c, d, parts
        if g.data then data, count, a, b, c, d, parts = unpack(g.data) else data, count, a, b, c, d, parts = glyphData(g.rings) end
        glyf[i], at = data, at + #data
        loca[i + 1] = u32(at)
        hmtx[i] = u16(g.code == 32 and EM / 4 or EM) .. u16(a)
        x0, y0, x1, y1 = min(x0, a), min(y0, b), max(x1, c), max(y1, d)
        points, contours = max(points, count), max(contours, parts)
    end

    -- cmap: runs of addresses that follow each other
    local groups = {}
    for i = 2, #list do
        local last = groups[#groups]
        if last and list[i].code == last[2] + 1 then last[2] = list[i].code else groups[#groups + 1] = { list[i].code, list[i].code, i - 1 } end
    end
    local runs = {}
    for i, g in ipairs(groups) do runs[i] = u32(g[1]) .. u32(g[2]) .. u32(g[3]) end
    -- format 4 can say only the space: segments 0x20 and the end mark
    local four = u16(4) .. u16(32) .. u16(0) .. u16(4) .. u16(4) .. u16(1) .. u16(0) .. u16(32) .. u16(0xFFFF) .. u16(0)
        .. u16(32) .. u16(0xFFFF) .. u16(1 - 32) .. u16(1) .. u16(0) .. u16(0)
    local twelve = u16(12) .. u16(0) .. u32(16 + 12 * #groups) .. u32(0) .. u32(#groups) .. concat(runs)
    local cmap = u16(0) .. u16(2) .. u16(3) .. u16(1) .. u32(20) .. u16(3) .. u16(10) .. u32(20 + #four) .. four .. twelve

    -- the names of the glyphs are the names of the icons
    local index, names = {}, {}
    for i, g in ipairs(list) do
        if i == 1 then index[i] = u16(0) elseif i == 2 then index[i] = u16(3)
        else
            local name = g.name:gsub("[^%w%._]", "_"):sub(1, 63)
            index[i], names[#names + 1] = u16(258 + #names), char(#name) .. name
        end
    end
    local post = u32(0x20000) .. u32(0) .. u16(-100) .. u16(100) .. u32(1) .. u32(0) .. u32(0) .. u32(0) .. u32(0) .. u16(#list) .. concat(index) .. concat(names)

    local said = {
        { 0, "Fluent UI System Icons (c) Microsoft, MIT; KOReader's icons, AGPL 3; UniOS" }, { 1, family }, { 2, "Regular" },
        { 3, family .. " " .. version }, { 4, family }, { 5, "Version " .. version }, { 6, (family:gsub("%s", "")) },
    }
    local records, strings, pos = {}, {}, 0
    for i, s in ipairs(said) do
        local wide = s[2]:gsub(".", "\0%0")
        records[i] = u16(3) .. u16(1) .. u16(0x409) .. u16(s[1]) .. u16(#wide) .. u16(pos)
        strings[i], pos = wide, pos + #wide
    end
    local name = u16(0) .. u16(#said) .. u16(6 + 12 * #said) .. concat(records) .. concat(strings)

    local up, down = EM - LOW, LOW
    local tables = {
        ["OS/2"] = u16(4) .. u16(EM) .. u16(400) .. u16(5) .. u16(0) .. (u16(1000) .. u16(1000) .. u16(0) .. u16(200)):rep(2) .. u16(100) .. u16(600) .. u16(0)
            .. ("\0"):rep(10) .. u32(1) .. u32(2 ^ 25) .. u32(2 ^ 26) .. u32(0) .. "UniO" .. u16(64) .. u16(32) .. u16(0xFFFF)
            .. u16(up) .. u16(-down) .. u16(0) .. u16(up) .. u16(down) .. u32(1) .. u32(0) .. u16(1000) .. u16(1400) .. u16(0) .. u16(32) .. u16(1),
        cmap = cmap, glyf = concat(glyf), loca = concat(loca), hmtx = concat(hmtx), name = name, post = post,
        head = u32(0x10000) .. u32(floor(version * 65536)) .. u32(0) .. u32(0x5F0F3CF5) .. u16(11) .. u16(EM) .. u32(0) .. u32(0xE4000000) .. u32(0) .. u32(0xE4000000)
            .. u16(x0) .. u16(y0) .. u16(x1) .. u16(y1) .. u16(0) .. u16(8) .. u16(2) .. u16(1) .. u16(0),
        hhea = u32(0x10000) .. u16(up) .. u16(-down) .. u16(0) .. u16(EM) .. u16(0) .. u16(0) .. u16(x1) .. u16(1) .. u16(0) .. u16(0)
            .. ("\0"):rep(8) .. u16(0) .. u16(#list),
        maxp = u32(0x10000) .. u16(#list) .. u16(points) .. u16(contours) .. u16(0) .. u16(0) .. u16(2) .. ("\0"):rep(16),
    }
    return IconFont.file(tables)
end

---------------------------------------------------------------- on the device

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return text
end

local function write(path, text)
    local f = io.open(path .. ".new", "wb")
    if not f then return false end
    local ok = f:write(text)
    f:close()
    return ok and os.rename(path .. ".new", path) and true or false
end

--- The glyph of an SVG file (or, on the device, of any picture), drawn `size` pixels large. nil: it can't be read or is empty.
function IconFont.trace(file, size)
    local bb
    if file:match("%.svg$") then
        local ok, svg = pcall(require("libs/libkoreader-nnsvg").new, file)
        if not ok then return nil end
        local w, h = svg:getSize()
        if not w or w <= 0 or h <= 0 then svg:free() return nil end
        local zoom = size / max(w, h)
        bb = require("ffi/blitbuffer").new(size, size, require("ffi/blitbuffer").TYPE_BBRGB32)
        svg:drawTo(bb, zoom, floor((size - w * zoom) / 2 + 0.5), floor((size - h * zoom) / 2 + 0.5))
        svg:free()
    else
        local ok, picture = pcall(function()
            return require("ui/renderimage"):renderImageFile(file, false, size, size)
        end)
        bb = ok and picture or nil
        if not bb or bb:getType() ~= require("ffi/blitbuffer").TYPE_BBRGB32 then if bb then bb:free() end return nil end
    end
    local w, h = bb:getWidth(), bb:getHeight()
    local data, stride = require("ffi").cast("uint8_t *", bb.data), tonumber(bb.stride)
    local light, opaque = {}, {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local p, i = y * stride + 4 * x, y * w + x
            light[i] = min(data[p], data[p + 1], data[p + 2]) / 255 -- a strong colour is dark, only white and greys are light
            opaque[i] = data[p + 3] / 255
        end
    end
    bb:free()
    local rings = IconFont.glyph(IconFont.ink(light, opaque, w, h), w, h)
    return #rings > 0 and rings or nil
end

local function dataDir() return require("datastorage"):getDataDir() .. "/icons" end

local system, own
local function tables()
    if not system then
        system = IconFont.addresses(read(require("apps/kos/iconmeanings").FILE) or "")
        own = IconFont.addresses(read(dataDir() .. "/icons.csv") or "")
        for name, code in pairs(IconFont.addresses(read(dataDir() .. "/words.csv") or "")) do own[name] = own[name] or code end
    end
    return system, own
end

--- The address of an icon by its name, or nil: it has none yet.
function IconFont.find(name)
    local s, o = tables()
    return s[name] or o[name]
end
function IconFont.address(name) local code = IconFont.find(name) return code and IconFont.text(code) end
function IconFont.char(name) local code = IconFont.find(name) return code and IconFont.utf8(code) end

--- Every icon that the built-in font does not have: { { name, file }, … }.
-- shared: { icons = , dir = } of apps/kos/iconshare.lua, optional.
function IconFont.newIcons(shared)
    local lfs, Share = require("libs/libkoreader-lfs"), require("apps/kos/iconshare")
    local s = tables()
    local out, seen = {}, {}
    local function add(name, file)
        if not seen[name] then seen[name] = true out[#out + 1] = { name, file } end
    end
    local function each(dir, fn)
        if lfs.attributes(dir, "mode") ~= "directory" then return end
        for f in lfs.dir(dir) do if f:match("%.svg$") then fn(f, dir .. "/" .. f) end end
    end
    each(dataDir(), function(f, path) add(IconFont.nameOf(f), path) end) -- the user's, first
    local ok, apps = pcall(function() return require("apps/kos/appregistry"):getApps() end)
    for _, app in ipairs(ok and apps or {}) do -- what programs bring themselves
        local found, file = pcall(function() return app.icon_file and app.icon_file() or app.icon_args and app.icon_args.file end)
        local name = "kos.app." .. app.id
        if found and type(file) == "string" and not s[name] and not file:find("/cache/", 1, true) and not file:find(IconFont.BUILT_IN, 1, true) then add(name, file) end
    end
    each(IconFont.BUILT_IN, function(f, path) -- brought by a module, or forgotten when the font was made
        local name = IconFont.nameOf(f)
        if not s[name] then add(name, path) end
    end)
    if shared then -- programs that only another device of the user has
        for name, o in pairs(shared.icons) do
            if o.kind == "program" and o.svg ~= "-" and not s[name] and lfs.attributes(Share.file(o, shared.dir)) then add(name, Share.file(o, shared.dir)) end
        end
    end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end

-- The words of the user as glyphs, and the letters in the user's own hand: a letter is a word too (apps/kos/handletters.lua). What was made is kept, so a new word costs only its own time.
local wordGlyphs, wordsBuilt = {}, nil
local function wordList()
    local ok, words = pcall(function() return require("apps/kos/wordicons").words().words end)
    local list = {}
    for key, r in pairs(ok and words or {}) do
        if not r.retired and r.series then list[#list + 1] = { name = "word." .. key, form = r.form, series = r.series } end
    end
    local fine, letters = pcall(function() return require("apps/kos/handletters").icons(IconFont.EM, LOW) end)
    for _, l in ipairs(fine and letters or {}) do list[#list + 1] = l end
    table.sort(list, function(a, b) return a.name < b.name end)
    local mark = {}
    for i, w in ipairs(list) do mark[i] = w.name .. "\t" .. w.form end
    return list, #list > 0 and require("ffi/sha2").md5(concat(mark, "\n")) or ""
end

local function wordGlyph(w)
    local had = wordGlyphs[w.name]
    if not had or had.form ~= w.form then
        had = { form = w.form, name = w.name, data = { glyphData(w.rings and w.rings() or require("apps/kos/wordsigns").rings(w.series, IconFont.EM, LOW)) } }
        wordGlyphs[w.name] = had
        return had, true
    end
    return had
end

-- Adds the words to the glyphs and gives new ones their address, the same on every device.
local function addWords(list, glyphs)
    tables()
    local names = {}
    for i, w in ipairs(list) do names[i] = w.name end
    local file = dataDir() .. "/words.csv"
    local before = read(file) or ""
    local text = before
    if #names > 0 or before ~= "" then
        text = IconFont.assign(before, names, function(name, taken)
            for _, code in pairs(own) do taken[code] = true end
            return require("apps/kos/iconshare").claim(name, taken)
        end)
    end
    if text ~= before then
        require("util").makePath(dataDir())
        write(file, text)
        system = nil
    end
    for _, w in ipairs(list) do
        local had = wordGlyph(w)
        had.code = IconFont.find(w.name)
        if had.code then glyphs[#glyphs + 1] = had end
    end
end

local ownFile
local function ownFont()
    local lfs, newest = require("libs/libkoreader-lfs"), nil
    if lfs.attributes(dataDir(), "mode") ~= "directory" then return nil end
    for f in lfs.dir(dataDir()) do
        local n = tonumber(f:match("^uniosIcons%-(%d+)%.ttf$"))
        if n and n > (newest or 0) then newest = n end
    end
    return newest and dataDir() .. "/uniosIcons-" .. newest .. ".ttf", newest or 0
end

--- Every text of UniOS can show the icons: the two fonts are asked for what the others don't have.
function IconFont.install()
    local Font = require("ui/font")
    local list = Font.fallbacks
    for i = #list, 1, -1 do if list[i]:find("uniosIcons", 1, true) or list[i]:find("uniosCharacters", 1, true) then table.remove(list, i) end end
    ownFile = ownFont()
    if ownFile then list[#list + 1] = ownFile end
    list[#list + 1] = IconFont.FILE
    list[#list + 1] = require("apps/kos/characters").FONT
    -- Texts made from now on look again. A text that is on the screen knows its characters by "font number 6": with another
    -- list behind the same face it would ask the wrong font, and "freetype error" ends UniOS. So it keeps its face.
    Font.faces = {}
end

-- What was traced is kept, so a new icon costs only its own time: a line per icon: name, file's time and size, rings.
local function loadTraced()
    local out = {}
    for line in (read(dataDir() .. "/uniosIcons.glyphs") or ""):gmatch("[^\n]+") do
        local name, stamp, rings = line:match("^([^\t]*)\t([^\t]*)\t(.*)$")
        if name then
            local list = {}
            for ring in rings:gmatch("[^;]+") do
                local r = {}
                for v in ring:gmatch("%-?%d+") do r[#r + 1] = tonumber(v) end
                list[#list + 1] = r
            end
            out[name] = { stamp = stamp, rings = list }
        end
    end
    return out
end

--- Finds what is new or changed and builds the device's own font again. now = true: at once; else an icon at a time, so
-- that nothing is held up. done(changed) is called at the end.
function IconFont.sync(now, done)
    if IconFont.running then IconFont.again = true return end
    IconFont.running = true
    local lfs = require("libs/libkoreader-lfs")
    -- first with the other devices: what they drew, and which address it has
    local Share = require("apps/kos/iconshare")
    local shared = { icons = {} }
    local good, err = pcall(function()
        local programs = {}
        for _, icon in ipairs(IconFont.newIcons()) do if icon[1]:find("^kos%.app%.") and not icon[2]:find(dataDir(), 1, true) then programs[#programs + 1] = icon end end
        if Share.sync(dataDir(), programs, IconFont.find) then require("apps/kos/appicons").seenAgain() end
        shared.icons, shared.dir = Share.read()
    end)
    if not good then require("logger").warn("icons are not shared:", err) end
    if not shared.dir then shared = { icons = {} } end
    local icons, had = IconFont.newIcons(shared.dir and shared), loadTraced()
    local traced, changed, i = {}, false, 0
    local s, o = tables()
    for name, e in pairs(shared.icons) do if not s[name] and o[name] and o[name] ~= e.code then changed = true end end
    local words, mark = wordList()
    local finish
    function finish()
        if not now and ((wordsBuilt or read(dataDir() .. "/words.mark") or "") ~= mark or changed) then -- a few words at a time
            local made = 0
            for _, w in ipairs(words) do
                if select(2, wordGlyph(w)) then made = made + 1 end
                if made >= 20 then return require("ui/uimanager"):scheduleIn(0.05, finish) end
            end
        end
        IconFont.running = false
        for name in pairs(had) do if not traced[name] then changed = true end end
        if (wordsBuilt or read(dataDir() .. "/words.mark") or "") ~= mark then changed = true end
        if changed then
            local names, glyphs = {}, {}
            local s = tables()
            for name, t in pairs(traced) do if #t.rings > 0 and not s[name] then names[#names + 1] = name end end
            local csv = dataDir() .. "/icons.csv"
            local before = read(csv) or ""
            local text = before
            for name, e in pairs(shared.icons) do if not s[name] then text = IconFont.place(text, name, e.code) end end
            text = IconFont.assign(text, names, Share.claim)
            if text ~= before then write(csv, text) end
            system = nil
            require("apps/kos/iconmeanings").forget()
            local lines = {}
            for name, t in pairs(traced) do
                local rings = {}
                for k, r in ipairs(t.rings) do rings[k] = concat(r, " ") end
                lines[#lines + 1] = name .. "\t" .. t.stamp .. "\t" .. concat(rings, ";")
                local code = IconFont.find(name)
                if code and code <= IconFont.OWN_LAST and #t.rings > 0 then glyphs[#glyphs + 1] = { code = code, name = name, rings = t.rings } end
            end
            table.sort(lines)
            addWords(words, glyphs)
            write(dataDir() .. "/words.mark", mark)
            wordsBuilt = mark
            write(dataDir() .. "/uniosIcons.glyphs", concat(lines, "\n") .. "\n")
            local old, number = ownFont()
            -- a new name each time: what is drawn already stays right, whatever is still open
            if #glyphs > 0 then write(("%s/uniosIcons-%d.ttf"):format(dataDir(), number + 1), IconFont.ttf(glyphs, "UniOS Own Icons", 1 + (number + 1) / 1000)) end
            if old then os.remove(old) end
            IconFont.install()
            require("ui/uimanager"):setDirty("all", "ui")
        end
        if done then done(changed) end
        if IconFont.again then IconFont.again = nil IconFont.sync(now) end
    end
    local function step()
        i = i + 1
        local icon = icons[i]
        if not icon then return finish() end
        local a = lfs.attributes(icon[2]) or {}
        local stamp = ("%s:%s:%s"):format(a.modification or 0, a.size or 0, icon[2])
        local known = had[icon[1]]
        if known and known.stamp == stamp then
            traced[icon[1]] = known
        else
            traced[icon[1]] = { stamp = stamp, rings = IconFont.trace(icon[2], 256) or {} } -- one that can't be read is not tried again
            changed = true
            if not now then return require("ui/uimanager"):scheduleIn(0.05, step) end
        end
        return step()
    end
    step()
end

--- Soon, and only once for many changes.
function IconFont.later(seconds)
    local UIManager = require("ui/uimanager")
    IconFont._later = IconFont._later or function() IconFont.sync() end
    UIManager:unschedule(IconFont._later)
    UIManager:scheduleIn(seconds or 2, IconFont._later)
end

local programs
--- The list of programs was made: is one there that was not before? (appregistry.lua)
function IconFont.seen(apps)
    local before, fresh = programs, false
    programs = {}
    for _, app in ipairs(apps) do
        programs[app.id] = true
        if before and not before[app.id] then fresh = true end
    end
    if fresh then IconFont.later(5) end
end

--- At the start of UniOS.
function IconFont.start()
    IconFont.install()
    IconFont.later(12)
    -- another device may have sent something: a look every ten minutes, which reads only the few journals
    local UIManager = require("ui/uimanager")
    local function again() IconFont.later(1) UIManager:scheduleIn(600, again) end
    UIManager:scheduleIn(600, again)
end

return IconFont
