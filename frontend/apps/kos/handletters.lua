-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The font of UniOS in the user's own hand (functions/myHand.function).

masih, 2026-12-30: "put the whole font in front of me, ask me to write it by hand, and replace the characters with whatever
I wrote … every letter is a word too, whose font is its icon, and icons can be made this way, with Fourier".

    letter    what the user wrote for one slot of apps/kos/handslots.lua (made by tools/handSlots.py: a Latin letter, a sign,
              or a Persian body without dots). Each stroke is x(θ) = Σ a_k cos(k θ), y(θ) = Σ b_k cos(k θ), k = 0 …,
              θ = 0 … π, at the part (1 - cos θ) / 2 of the way, never the time. Units: the line is y = 0, y grows downwards, small letters are 50 high
    glyph     made of a letter: ends that join reach the next letter at the height JOIN, dots and signs find their place, a
              form that was not written is made from the one that was. A letter that is missing stays as the font has it
    font      the font UniOS brings with these glyphs in it, Regular and Bold from the same strokes

One line per change in <home>/kosMagic/letters.jsonl, append only, the newest of a letter counts:
{ letter = slot, line = "a0 b0 a1 b1 …;…", raw = "x y x y …;…" as it was written, wide =, high = percent, soft =, at = ms }.
resources/handLetters.jsonl, when there is one, brings letters written elsewhere (the page tools/handPage).

    local H = HandLetters.new(path, more)      H:write(slot, strokes, how)   H:get(slot)   H:clear(slot)
    HandLetters.fontOf(base, letters, pen)     the TrueType file, a string
    HandLetters.start()                        on the device: the newest font is used; HandLetters.later() makes it again
Pure Lua up to "on the device": tests/kos/handletterstest.lua.
]]

local MC = require("apps/kos/magiccharset")

local HandLetters = {
    UNIT = 10.2, SIDE = 9, JOIN = -4, PENS = { Regular = 8.2, Bold = 12.4 }, -- as in tools/handFont.py
    MOST = 48, SAMPLES = 256, SOFT = 20,
    BESIDE = 11, -- a dot is at least this far from the line of its letter
}
local abs, floor, max, min, sqrt, cos, pi, huge = math.abs, math.floor, math.max, math.min, math.sqrt, math.cos, math.pi, math.huge

local function length(p)
    local n = 0
    for i = 2, #p do n = n + sqrt((p[i][1] - p[i - 1][1]) ^ 2 + (p[i][2] - p[i - 1][2]) ^ 2) end
    return n
end

---------------------------------------------------------------- one stroke

-- n points along the way at s = (1 - cos θ) / 2, θ = 0 … π, as a hand goes: slow at both ends. Seen from θ the line stands still
-- at its ends, so its cosine series has no corner there: a straight line is one term, and a smooth one needs few.
local function walk(p, n)
    local all, out, done, i = length(p), {}, 0, 2
    for k = 0, n - 1 do
        local want = all * (1 - cos(pi * k / (n - 1))) / 2
        local d = sqrt((p[i][1] - p[i - 1][1]) ^ 2 + (p[i][2] - p[i - 1][2]) ^ 2)
        while i < #p and done + d < want do
            done, i = done + d, i + 1
            d = sqrt((p[i][1] - p[i - 1][1]) ^ 2 + (p[i][2] - p[i - 1][2]) ^ 2)
        end
        local t = d > 0 and min(1, max(0, (want - done) / d)) or 0
        out[k + 1] = { p[i - 1][1] + t * (p[i][1] - p[i - 1][1]), p[i - 1][2] + t * (p[i][2] - p[i - 1][2]) }
    end
    return out
end

--- The terms { a0, b0, a1, b1, … } of a stroke, as few as it needs to be nowhere further than `off` from it.
function HandLetters.terms(raw, off)
    if length(raw) < 3 then -- a dot
        local x, y = 0, 0
        for _, q in ipairs(raw) do x, y = x + q[1] / #raw, y + q[2] / #raw end
        return { x, y }
    end
    local n, f, left = HandLetters.SAMPLES, {}, {}
    local p = walk(raw, n)
    for i = 1, n do left[i] = { 0, 0 } end
    for k = 0, HandLetters.MOST do
        local a, b = 0, 0
        for i, q in ipairs(p) do
            local c = cos(pi * k * (i - 1) / (n - 1)) * ((i == 1 or i == n) and 0.5 or 1)
            a, b = a + q[1] * c, b + q[2] * c
        end
        local m = (k == 0 and 1 or 2) / (n - 1)
        a, b = a * m, b * m
        f[2 * k + 1], f[2 * k + 2] = a, b
        local worst = 0
        for i, q in ipairs(p) do
            local c, l = cos(pi * k * (i - 1) / (n - 1)), left[i]
            l[1], l[2] = l[1] + a * c, l[2] + b * c
            worst = max(worst, (q[1] - l[1]) ^ 2 + (q[2] - l[2]) ^ 2)
        end
        if k > 0 and worst < off * off then break end
    end
    return f
end

--- The line of the terms, as points.
function HandLetters.points(f)
    if #f <= 2 then return { { f[1], f[2] }, { f[1] + 0.1, f[2] } } end
    local n, out = 24 + 3 * #f, {}
    for i = 0, n do
        local x, y = 0, 0
        for k = 0, #f / 2 - 1 do
            local c = cos(pi * k * i / n)
            x, y = x + f[2 * k + 1] * c, y + f[2 * k + 2] * c
        end
        out[i + 1] = { x, y }
    end
    return out
end

--- "M x y C …" of tools/handFont.py as points.
function HandLetters.curve(d)
    local v, out = {}, {}
    for n in d:gmatch("%-?[%d%.]+") do v[#v + 1] = tonumber(n) end
    out[1] = { v[1], v[2] }
    for i = 1, #v - 7, 6 do
        for k = 1, 12 do
            local t = k / 12
            local a, b, c, e = (1 - t) ^ 3, 3 * t * (1 - t) ^ 2, 3 * t * t * (1 - t), t ^ 3
            out[#out + 1] = { a * v[i] + b * v[i + 2] + c * v[i + 4] + e * v[i + 6], a * v[i + 1] + b * v[i + 3] + c * v[i + 5] + e * v[i + 7] }
        end
    end
    return out
end

local function lists(text)
    local out = {}
    for part in (text or ""):gmatch("[^;]+") do
        local t = {}
        for n in part:gmatch("%S+") do t[#t + 1] = tonumber(n) end
        if #t >= 2 then out[#out + 1] = t end
    end
    return out
end

--- Strokes { { {x, y}, … }, … } as they were written, to the terms of the letter as it is seen.
function HandLetters.lines(raw, wide, high, soft)
    local off, out = 0.35 + 4 * ((soft or HandLetters.SOFT) / 100) ^ 1.5, {}
    for i, s in ipairs(raw) do
        local p = {}
        for k, q in ipairs(s) do p[k] = { q[1] * (wide or 100) / 100, q[2] * (high or 100) / 100 } end
        out[i] = HandLetters.terms(p, off)
    end
    return out
end

---------------------------------------------------------------- a letter as a glyph

local function box(strokes)
    local b = { huge, huge, -huge, -huge }
    for _, s in ipairs(strokes) do for _, q in ipairs(s) do
        b[1], b[2], b[3], b[4] = min(b[1], q[1]), min(b[2], q[2]), max(b[3], q[1]), max(b[4], q[2])
    end end
    return b
end

--- A stroke from the letter to where the next one begins; side = -1 to the left, 1 to the right. Returns the edge.
-- asWritten: the pen's own end leads there. Otherwise it starts from the nearest place of the line.
local function join(strokes, side, asWritten)
    local JOIN, b = HandLetters.JOIN, box(strokes)
    local best, from = huge, nil
    for _, s in ipairs(strokes) do
        for i, q in ipairs(s) do
            if not asWritten or i == 1 or i == #s then
                local far = side < 0 and q[1] - b[1] or b[3] - q[1]
                local cost = far + (asWritten and 0 or 1.5 * abs(q[2] - JOIN))
                if cost < best then best, from = cost, q end
            end
        end
    end
    local d = 4 + 0.8 * abs(from[2] - JOIN)
    local edge = side < 0 and min(from[1] - d, asWritten and huge or b[1] - 4) or max(from[1] + d, asWritten and -huge or b[3] + 4)
    local way = {}
    for i = 0, 12 do
        local t = i / 12
        way[i + 1] = { from[1] + (edge - from[1]) * t, from[2] + (JOIN - from[2]) * t * t * (3 - 2 * t) }
    end
    strokes[#strokes + 1] = way
    return edge
end

--- The strokes (points) and the width of glyph `g` of handslots.lua, from the terms of its letter; j: what the slot joins.
function HandLetters.glyph(g, lines, j)
    local S, strokes = HandLetters.SIDE, {}
    for i, f in ipairs(lines) do strokes[i] = HandLetters.points(f) end
    local left, right
    if j:find("l", 1, true) then left = join(strokes, -1, true) elseif g.j:find("l", 1, true) then left = join(strokes, -1) end
    if j:find("r", 1, true) then right = join(strokes, 1, true) elseif g.j:find("r", 1, true) then right = join(strokes, 1) end
    local b, old = box(strokes), g.b
    local x0, x1 = left or b[1] - S, right or b[3] + S
    if g.w then -- figures are all equally wide
        local k = min(1, g.w / max(b[3] - b[1], 1))
        if k < 1 then
            for _, s in ipairs(strokes) do for _, q in ipairs(s) do q[1] = q[1] * k end end
            b[1], b[3] = b[1] * k, b[3] * k
        end
        x0 = (b[1] + b[3]) / 2 - g.w / 2 - S
        x1 = x0 + g.w + 2 * S
    end
    local ink = #strokes
    for _, e in ipairs(g.x) do -- dots and signs: inside the letter where they were in it, outside as far from it as they were
        local x = b[1] + (b[3] - b[1]) * max(0, min(1, (e.at[1] - old[1]) / max(old[3] - old[1], 1)))
        local y = e.at[2] < old[2] and b[2] - (old[2] - e.at[2]) or e.at[2] > old[4] and b[4] + e.at[2] - old[4]
            or b[2] + (b[4] - b[2]) * (e.at[2] - old[2]) / max(old[4] - old[2], 1)
        local up, more = e.at[2] < (old[2] + old[4]) / 2, {}
        for i, d in ipairs(e.d) do more[i] = HandLetters.curve(d) end
        local function touches()
            for _, m in ipairs(more) do for _, q in ipairs(m) do
                for i = 1, ink do for _, p in ipairs(strokes[i]) do
                    if (p[1] - x - q[1]) ^ 2 + (p[2] - y - q[2]) ^ 2 < HandLetters.BESIDE ^ 2 then return true end
                end end
            end end
        end
        for _ = 1, 40 do
            if not touches() then break end
            y = y + (up and -2 or 2)
        end
        for _, m in ipairs(more) do
            for _, q in ipairs(m) do q[1], q[2] = q[1] + x, q[2] + y end
            strokes[#strokes + 1] = m
        end
    end
    if #g.x > 0 and not g.w then -- a sign wider than its letter does not lie over the next one
        local all = box(strokes)
        if not left then x0 = min(x0, all[1] - 3) end
        if not right then x1 = max(x1, all[3] + 3) end
    end
    for _, s in ipairs(strokes) do for _, q in ipairs(s) do q[1] = q[1] - x0 end end
    return strokes, x1 - x0
end

--- All glyphs that `letters` ({ [slot] = record }) change: { [glyph name] = { strokes =, width = } }.
function HandLetters.glyphs(letters)
    local data, joins, lines, out = require("apps/kos/handslots"), {}, {}, {}
    for _, s in ipairs(data.slots) do joins[s.k] = s.j end
    for k, r in pairs(letters) do lines[k] = lists(r.line) end
    for name, g in pairs(data.glyphs) do
        if lines[g.s] and #lines[g.s] > 0 and joins[g.s] then
            local strokes, width = HandLetters.glyph(g, lines[g.s], joins[g.s])
            out[name] = { strokes = strokes, width = width }
        end
    end
    return out
end

--- What the pen leaves of the strokes, for a font: unit = font units per unit here.
function HandLetters.rings(strokes, pen, unit)
    local rings, WordSigns = {}, require("apps/kos/wordsigns")
    for _, s in ipairs(strokes) do
        local way = {}
        for i, q in ipairs(s) do way[i] = { q[1] * unit, -q[2] * unit } end
        for _, r in ipairs(WordSigns.pen(way, pen * unit / 2, 1.2 * unit / 10, 16)) do rings[#rings + 1] = r end
    end
    return rings
end

---------------------------------------------------------------- into the font

local function r16(s, at) local a, b = s:byte(at, at + 1) return a * 256 + b end
local function r32(s, at) return r16(s, at) * 65536 + r16(s, at + 2) end
local function s16(s, at) local v = r16(s, at) return v >= 32768 and v - 65536 or v end
local function u16(v) v = floor(v + 0.5) % 65536 return string.char(floor(v / 256), v % 256) end
local function u32(v) return u16(floor(v / 65536)) .. u16(v % 65536) end
local function put(s, at, new) return s:sub(1, at - 1) .. new .. s:sub(at + #new) end -- at counts from 1

--- The font `base` (a TrueType file as text, with the names of its glyphs) with the user's letters in it. nil when none is in it.
-- Its rules, addresses and all other glyphs stay.
function HandLetters.fontOf(base, letters, pen)
    local T = {}
    for i = 0, r16(base, 5) - 1 do
        local at = 13 + 16 * i
        T[base:sub(at, at + 3)] = base:sub(r32(base, at + 8) + 1, r32(base, at + 8) + r32(base, at + 12))
    end
    local count, long, metrics = r16(T.maxp, 5), r16(T.head, 51) == 1, r16(T.hhea, 35)
    assert(r32(T.post, 1) == 0x20000, "the glyphs have no names")
    local strings, at = {}, 35 + 2 * count
    while at <= #T.post do
        local n = T.post:byte(at)
        strings[#strings + 1] = T.post:sub(at + 1, at + n)
        at = at + 1 + n
    end
    local new, any = HandLetters.glyphs(letters), false
    local glyf, loca, hmtx, size = {}, { u32(0) }, {}, 0
    local bounds, points, contours, widest = { s16(T.head, 37), s16(T.head, 39), s16(T.head, 41), s16(T.head, 43) }, r16(T.maxp, 7), r16(T.maxp, 9), 0
    local IconFont = require("apps/kos/iconfont")
    for g = 0, count - 1 do
        local index = r16(T.post, 35 + 2 * g)
        local mine = index >= 258 and new[strings[index - 257]]
        local data, width, side
        if mine then
            local n, x0, y0, x1, y1, parts
            data, n, x0, y0, x1, y1, parts = IconFont.glyphData(HandLetters.rings(mine.strokes, pen, HandLetters.UNIT))
            width, side, any = floor(mine.width * HandLetters.UNIT + 0.5), x0, true
            points, contours = max(points, n), max(contours, parts)
            bounds = { min(bounds[1], x0), min(bounds[2], y0), max(bounds[3], x1), max(bounds[4], y1) }
        else
            local from, to
            if long then from, to = r32(T.loca, 4 * g + 1), r32(T.loca, 4 * g + 5) else from, to = 2 * r16(T.loca, 2 * g + 1), 2 * r16(T.loca, 2 * g + 3) end
            data = T.glyf:sub(from + 1, to)
            data = data .. ("\0"):rep(-#data % 4)
            width = r16(T.hmtx, 4 * min(g, metrics - 1) + 1)
            side = g < metrics and s16(T.hmtx, 4 * g + 3) or s16(T.hmtx, 4 * metrics + 2 * (g - metrics) + 1)
        end
        size, widest = size + #data, max(widest, width)
        glyf[g + 1], loca[g + 2], hmtx[g + 1] = data, u32(size), u16(width) .. u16(side)
    end
    if not any then return nil end
    T.glyf, T.loca, T.hmtx = table.concat(glyf), table.concat(loca), table.concat(hmtx)
    T.maxp = put(put(T.maxp, 7, u16(points)), 9, u16(contours))
    T.hhea = put(put(T.hhea, 11, u16(widest)), 35, u16(count))
    T.head = put(put(put(T.head, 9, u32(0)), 37, u16(bounds[1]) .. u16(bounds[2]) .. u16(bounds[3]) .. u16(bounds[4])), 51, u16(1))
    return IconFont.file(T)
end

---------------------------------------------------------------- what was written

local Letters = {}
Letters.__index = Letters

--- more: files that are only read. Of all lines about a letter the one written last counts.
function HandLetters.new(path, more, device)
    local self = setmetatable({ path = path, device = device or "this", letters = {} }, Letters)
    for _, file in ipairs({ path, unpack(more or {}) }) do
        local f = io.open(file, "r")
        if f then
            for line in f:lines() do
                local ok, r = pcall(MC.decodeRecord, line)
                if ok and r and r.letter and r.line then self:_load(r) end
            end
            f:close()
        end
    end
    return self
end

function Letters:_load(r)
    local had = self.letters[r.letter]
    if not had or (r.at or 0) >= (had.at or 0) then self.letters[r.letter] = r end
end

function Letters:get(slot)
    local r = self.letters[slot]
    return r and r.line ~= "" and r or nil
end

--- The strokes of a letter as they were written, points.
function Letters:raw(slot)
    local out = {}
    for i, v in ipairs(lists((self.letters[slot] or {}).raw)) do
        out[i] = {}
        for k = 1, #v - 1, 2 do out[i][#out[i] + 1] = { v[k], v[k + 1] } end
    end
    return out
end

local function text(list, form)
    local out = {}
    for i, v in ipairs(list) do
        local t = {}
        for k, n in ipairs(v) do t[k] = (form:format(n):gsub("%.?0+$", "")) if t[k] == "" or t[k] == "-" or t[k] == "-0" then t[k] = "0" end end
        out[i] = table.concat(t, " ")
    end
    return table.concat(out, ";")
end

--- raw = strokes of points; how = { wide =, high =, soft = } in percent.
function Letters:write(slot, raw, how)
    how = how or {}
    local flat = {}
    for i, s in ipairs(raw) do
        flat[i] = {}
        for _, q in ipairs(s) do flat[i][#flat[i] + 1] = q[1] flat[i][#flat[i] + 1] = q[2] end
    end
    local r = { letter = slot, line = text(HandLetters.lines(raw, how.wide, how.high, how.soft), "%.2f"), raw = text(flat, "%.1f"),
        wide = how.wide or 100, high = how.high or 100, soft = how.soft or HandLetters.SOFT, kind = "letter",
        at = max(os.time() * 1000, ((self.letters[slot] or {}).at or 0) + 1), addedAt = os.date("%Y-%m-%dT%H:%M:%S"), device = self.device }
    self:_load(r)
    self:_write(r)
    if self.changed then self.changed(slot) end
    return r
end

--- The letter is as the font has it again. What was written stays in the file.
function Letters:clear(slot) return self:write(slot, {}) end

function Letters:_write(r)
    local f = self.path and io.open(self.path, "a")
    if f then f:write(MC.encodeRecord(r), "\n") f:close() end
end

function Letters:count()
    local n = 0
    for k in pairs(self.letters) do if self:get(k) then n = n + 1 end end
    return n
end

--- One text that changes whenever a letter does.
function Letters:mark()
    local t = {}
    for k, r in pairs(self.letters) do if r.line ~= "" then t[#t + 1] = k .. "=" .. r.line end end
    table.sort(t)
    return table.concat(t, "\n")
end

---------------------------------------------------------------- on the device

local BROUGHT = "resources/handLetters.jsonl"
local letters

function HandLetters.letters()
    if not letters then
        local dir = require("apps/kos/home").get() .. "/kosMagic"
        local FileGate = require("apps/kos/filegate")
        FileGate.as(FileGate.SYSTEM, function() require("util").makePath(dir) end)
        letters = HandLetters.new(dir .. "/letters.jsonl", { BROUGHT }, tostring(require("device").model or "device"))
        local write = letters._write
        letters._write = function(self, r) FileGate.as(FileGate.SYSTEM, function() write(self, r) end) end
        letters.changed = function() HandLetters.later(2) end
    end
    return letters
end

local function dir() return require("datastorage"):getDataDir() .. "/icons" end
local function read(path) local f = io.open(path, "rb") if not f then return nil end local s = f:read("*a") f:close() return s end

--- The newest font made here: { Regular = file, Bold = file }, its number, its mark.
local function newest()
    local n, mark = (read(dir() .. "/myHand.mark") or ""):match("^(%d+)\n(.*)$")
    if not n then return nil, 0 end
    local files = { Regular = ("%s/UniOSMyHand-%s-Regular.ttf"):format(dir(), n), Bold = ("%s/UniOSMyHand-%s-Bold.ttf"):format(dir(), n) }
    local util = require("util")
    return util.fileExists(files.Regular) and util.fileExists(files.Bold) and files or nil, tonumber(n), mark
end

--- The files UniOS writes with: the user's own, else the ones it brings (ui/font.lua).
function HandLetters.files() return (newest()) end

--- Makes the font again when a letter changed. A new name each time: what is on the screen keeps the file it was drawn with.
function HandLetters.sync()
    local L, sha = HandLetters.letters(), require("ffi/sha2").md5
    local base = {}
    for style in pairs(HandLetters.PENS) do base[style] = read("resources/icons/UniOSHand-" .. style .. ".ttf") end
    if not base.Regular or not base.Bold then return end
    local mark = sha(L:mark() .. "\n" .. sha(base.Regular))
    local files, n, had = newest()
    local damaged = files and G_reader_settings:nilOrTrue("kos_hand_font") and require("ui/font").fontmap.cfont ~= files.Regular
    if had == mark and not damaged or not had and L:count() == 0 then return end
    require("util").makePath(dir())
    for style, pen in pairs(HandLetters.PENS) do
        local font = HandLetters.fontOf(base[style], L.letters, pen) or base[style]
        local f = io.open(("%s/UniOSMyHand-%d-%s.ttf"):format(dir(), n + 1, style), "wb")
        if not f then return end
        f:write(font)
        f:close()
    end
    local f = io.open(dir() .. "/myHand.mark", "wb")
    if not f then return end
    f:write(n + 1, "\n", mark)
    f:close()
    require("ui/font"):useHand()
    -- open texts still read the font they were made with, so it goes at the next change, not now
    for style in pairs(HandLetters.PENS) do if n > 1 then os.remove(("%s/UniOSMyHand-%d-%s.ttf"):format(dir(), n - 1, style)) end end
    require("apps/kos/iconfont").later(1) -- every letter is a word with an icon
    require("ui/uimanager"):setDirty("all", "ui")
    return files
end

function HandLetters.later(seconds)
    local UIManager = require("ui/uimanager")
    HandLetters._later = HandLetters._later or function()
        local ok, err = pcall(HandLetters.sync)
        if not ok then require("logger").warn("the font of the user's hand:", err) end
    end
    UIManager:unschedule(HandLetters._later)
    UIManager:scheduleIn(seconds or 2, HandLetters._later)
end

--- The letters as words for the font of all icons (apps/kos/iconfont.lua): { name = "letter.پ", form =, rings = function }.
function HandLetters.icons(em, low)
    local out = {}
    for name, g in pairs(HandLetters.glyphs(HandLetters.letters().letters)) do
        local code = tonumber(name:match("^uni(%x+)$") or "", 16)
        if code then
            local b, form = box(g.strokes), {}
            for i, s in ipairs(g.strokes) do for _, q in ipairs(s) do form[#form + 1] = ("%d,%d"):format(q[1] * 10, q[2] * 10) end form[#form + 1] = i end
            out[#out + 1] = { name = "letter." .. require("apps/kos/iconfont").utf8(code), form = require("ffi/sha2").md5(table.concat(form, " ")), rings = function()
                local k, way = em * 20 / 24 / max(b[3] - b[1], b[4] - b[2], 40), {}
                for i, s in ipairs(g.strokes) do
                    way[i] = {}
                    for j, q in ipairs(s) do way[i][j] = { em / 2 / k + q[1] - (b[1] + b[3]) / 2, -(em / 2 - low) / k + q[2] - (b[2] + b[4]) / 2 } end
                end
                return HandLetters.rings(way, em * 1.2 / 24 / k, k)
            end }
        end
    end
    return out
end

function HandLetters.start() HandLetters.later(8) end

return HandLetters
