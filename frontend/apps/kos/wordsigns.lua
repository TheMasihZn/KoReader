-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A character for every word that is typed: the line of a finger gliding over the word's keys, kept as its Fourier series.

    glide     the path over the keys (apps/kos/wordfeed.lua), written like by hand: no hard angles, a sharp corner is a small
              twist. A letter written twice is a loop and a letter on a straight way a small bend ("to", "too"). Where the
              line would still be that of another word ("we" and "as" are both a stroke to the side), it gets a loop at one
              of its letters, so every word has a character of its own
    series    along the way s = 0..1 (never the time) the line there and back is a periodic function, so it is
                  x(s) = Σ a_k cos(π k s),  y(s) = Σ b_k cos(π k s),  k = 1 … TERMS
              The pairs (a_k, b_k) are the character; k = 0 would only say where it lies. It is drawn from them alone,
              and it has as few as it needs: enough to look like its line and to stay nearer to it than any other word
    compare   as complex numbers z_k = a_k + i b_k, c = Σ z_k conj(w_k) / (|z| |w|): |c| is how alike two characters are
              whatever their place, size and angle, and arg c is the angle between them. The angle is not thrown away: it
              decides between characters that are turned pictures of each other
    change    corners   every pair times exp(-c k²): high terms are the corners
              angle     every pair turned by the same angle
              width     a_k times w
              terms     only the first n
              strength  one pair times a number

One line per change in <home>/kosMagic/words.jsonl, append only, the newest of a word counts. A word that the user
changed, drew or forgot (own = true, retired = true) is never made again by typing.

    local W = WordSigns.new(path, { device = })
    W:typed(entry)                 an entry of WordFeed -> the new record, or nil (known already, no line, forgotten)
    W:drawn(word, points)          the user's own line for a word        W:change(word, how)   how = WordSigns.HOW's keys
    W:icon(word)                   the character of any word, typed or not           WordSigns.svg(series)  it as a picture
    W:forget(word), W:list(), W:get(word), W:find(points, n)
Pure Lua: tests/kos/wordsignstest.lua.
]]

local MC = require("apps/kos/magiccharset")

local WordSigns = {
    TERMS = 32, PREFIX = "f1:", UNIT = 8192,
    ENOUGH = 0.09, -- what the left out terms may be of a character, as WordSigns.compare measures it
    DRAWN = 0.18,  -- how far the line drawn from the terms may be from the whole one
    SURE = 0.30,   -- this near it is written at once, up to NEAR it is only offered
    NEAR = 0.40,   -- how far a drawing may be from a word's character
    TURN = 0.25,   -- what a quarter turn adds to the distance
    APART = 0.25,  -- how far two words' characters are from each other at least, where a loop can do it
    LOOP = 0.35, TWIST = 0.32, BEND = 0.28, -- in parts of the distance between two keys
    STRAIGHT = math.rad(14), SHARP = math.rad(100),
    HOW = { corners = 0, angle = 0, width = 100, terms = 32 }, -- unchanged; and strength = { [k] = percent }
}

local function hypot(a, b) return math.sqrt(a * a + b * b) end

---------------------------------------------------------------- the glide

--- An arc that touches the way (ux, uy) at q and turns by `angle`, positive = to the left as seen on the screen.
local function circle(line, q, ux, uy, radius, angle)
    local n, r = math.max(4, math.ceil(math.abs(angle) / 0.5)), angle > 0 and radius or -radius
    for k = 0, n do
        local w = angle * k / n
        line[#line + 1] = { q[1] + math.abs(r) * ux * math.sin(math.abs(w)) + r * uy * (1 - math.cos(w)),
            q[2] + math.abs(r) * uy * math.sin(math.abs(w)) - r * ux * (1 - math.cos(w)) }
    end
end

--- The way a finger takes along `path` ({ {x, y}, … } in 0..1 of the keys' box, `aspect` = its width / height).
-- loops = { [n] = 1 or -1 }: a loop at the n-th place, to its left or right. Returns the line and the number of places;
-- nil when the word has fewer than two different places.
function WordSigns.glide(path, aspect, keys, loops)
    local p, key = {}, math.huge
    for i, q in ipairs(path or {}) do p[i] = { q[1] * (aspect or 1), q[2] } end
    local all = {}
    for _, q in pairs(keys or {}) do all[#all + 1] = { q[1] * (aspect or 1), q[2] } end
    if #all < 2 then all = p end
    for i = 1, #all do for j = i + 1, #all do
        local d = hypot(all[i][1] - all[j][1], all[i][2] - all[j][2])
        if d > 1e-3 then key = math.min(key, d) end
    end end
    if key == math.huge then return nil end

    -- the places without repeats, and how often each letter follows itself
    local at = {}
    for _, q in ipairs(p) do
        local l = at[#at]
        if l and hypot(l[1] - q[1], l[2] - q[2]) < 1e-3 then l.again = (l.again or 0) + 1 else at[#at + 1] = { q[1], q[2] } end
    end
    if #at < 2 then return nil end

    local line = {}
    for i, q in ipairs(at) do
        local a, b = at[i - 1] or q, at[i + 1] or q
        local d1, d2 = hypot(q[1] - a[1], q[2] - a[2]), hypot(b[1] - q[1], b[2] - q[2])
        local ux, uy -- the way the finger comes, or goes at the beginning
        if d1 > 0 then ux, uy = (q[1] - a[1]) / d1, (q[2] - a[2]) / d1 else ux, uy = (b[1] - q[1]) / d2, (b[2] - q[2]) / d2 end
        local turn = d1 > 0 and d2 > 0 and math.atan2(ux * (b[2] - q[2]) - uy * (b[1] - q[1]), ux * (b[1] - q[1]) + uy * (b[2] - q[2])) or 0
        local side = loops and loops[i]
        if q.again or side then
            circle(line, q, ux, uy, WordSigns.LOOP * key, (side or 1) * 2 * math.pi * (q.again or 1))
        elseif math.abs(turn) > WordSigns.SHARP then -- the long way round: a small twist instead of an angle
            circle(line, q, ux, uy, WordSigns.TWIST * key, turn > 0 and 2 * math.pi - turn or -2 * math.pi - turn)
        elseif d1 > 0 and d2 > 0 and math.abs(turn) < WordSigns.STRAIGHT then
            line[#line + 1] = { q[1] + uy * WordSigns.BEND * key, q[2] - ux * WordSigns.BEND * key }
        else
            line[#line + 1] = { q[1], q[2] }
        end
    end
    for _ = 1, 2 do -- the corners as a finger takes them
        local s = { line[1] }
        for i = 1, #line - 1 do
            local a, b = line[i], line[i + 1]
            if i > 1 then s[#s + 1] = { 0.8 * a[1] + 0.2 * b[1], 0.8 * a[2] + 0.2 * b[2] } end
            if i < #line - 1 then s[#s + 1] = { 0.2 * a[1] + 0.8 * b[1], 0.2 * a[2] + 0.8 * b[2] } end
        end
        s[#s + 1] = line[#line]
        line = s
    end
    return line, #at
end

---------------------------------------------------------------- the series

--- The pairs { {a, b}, … } of a line; the larger side of the line's box is 1.
local COS = {}
function WordSigns.series(points)
    local n = 256
    if not COS[1] then
        for k = 1, WordSigns.TERMS do COS[k] = {} for i = 1, n do COS[k][i] = math.cos(math.pi * k * (i - 1) / (n - 1)) end end
    end
    local p = MC.resample(points, n)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(p) do x0, x1, y0, y1 = math.min(x0, q[1]), math.max(x1, q[1]), math.min(y0, q[2]), math.max(y1, q[2]) end
    local size = math.max(x1 - x0, y1 - y0)
    if size <= 0 then return nil end
    local out = {}
    for k = 1, WordSigns.TERMS do
        local a, b = 0, 0
        for i, q in ipairs(p) do
            local c = COS[k][i] * ((i == 1 or i == n) and 0.5 or 1)
            a, b = a + (q[1] - x0) * c, b + (q[2] - y0) * c
        end
        out[k] = { 2 * a / (n - 1) / size, 2 * b / (n - 1) / size }
    end
    return out
end

--- The line drawn from the pairs alone, as n points around (0, 0).
function WordSigns.draw(series, n)
    n = n or 128
    local out = {}
    for i = 1, n do
        local s, x, y = (i - 1) / (n - 1), 0, 0
        for k, c in ipairs(series) do
            local w = math.cos(math.pi * k * s)
            x, y = x + c[1] * w, y + c[2] * w
        end
        out[i] = { x, y }
    end
    return out
end

--- The terms of the line that the terms draw. With few terms the pen is not equally fast everywhere on its way, but a hand's
-- line is measured in equal steps, so this is what a drawing has to be compared with.
function WordSigns.even(series) return WordSigns.series(WordSigns.draw(series, 160)) end

--- The same character with other corners, angle, width, number of terms or strength of a term.
function WordSigns.changed(series, how)
    how = how or {}
    local a = math.rad(how.angle or 0)
    local cos, sin, wide = math.cos(a), math.sin(a), (how.width or 100) / 100
    local soft = (how.corners or 0) / 100 * 0.06
    local out = {}
    for k, c in ipairs(series) do
        local f = k > (how.terms or WordSigns.TERMS) and 0 or math.exp(-soft * k * k) * ((how.strength or {})[k] or 100) / 100
        local x, y = c[1] * wide * f, c[2] * f
        out[k] = { x * cos - y * sin, x * sin + y * cos }
    end
    return out
end

--- How far two characters are from each other, 0 = the same, at any place, size and angle; and the angle from b to a.
function WordSigns.compare(a, b)
    local re, im, aa, bb = 0, 0, 0, 0
    for k = 1, math.max(#a, #b) do
        local p, q = a[k], b[k]
        if p then aa = aa + p[1] * p[1] + p[2] * p[2] end
        if q then bb = bb + q[1] * q[1] + q[2] * q[2] end
        if p and q then re, im = re + p[1] * q[1] + p[2] * q[2], im + p[2] * q[1] - p[1] * q[2] end
    end
    if aa == 0 or bb == 0 then return 2, 0 end
    local c = math.min(1, math.sqrt(re * re + im * im) / math.sqrt(aa * bb))
    return math.sqrt(2 - 2 * c), math.atan2(im, re)
end

--- The distance with the angle counted: what decides which character a drawing is.
function WordSigns.distance(a, b)
    local d, angle = WordSigns.compare(a, b)
    return d + WordSigns.TURN * math.abs(angle) / (math.pi / 2), d, angle
end

--- How near the nearest of the others is.
function WordSigns.nearest(series, others)
    local nearest = math.huge
    for _, o in ipairs(others or {}) do nearest = math.min(nearest, (WordSigns.distance(series, o))) end
    return nearest
end

--- As few terms as the character needs: it still looks like itself, and is nearer to itself than to any of the others.
function WordSigns.least(series, others)
    local limit = math.min(WordSigns.DRAWN, WordSigns.nearest(series, others) / 2)
    local short = {}
    for k = 1, #series do
        short[k] = series[k]
        if WordSigns.compare(short, series) <= WordSigns.ENOUGH and WordSigns.compare(WordSigns.even(short), series) <= limit then break end
    end
    return short
end

--- The character of a word that lies apart from the others: its plain line, or the first with a loop that does.
function WordSigns.own(e, others)
    local line, places = WordSigns.glide(e.path, e.aspect, e.keys)
    if not line then return nil end
    local best, far = nil, -1
    local function try(loops)
        local series = WordSigns.series(loops and WordSigns.glide(e.path, e.aspect, e.keys, loops) or line)
        local short = WordSigns.least(series, others)
        local d = WordSigns.nearest(WordSigns.even(short), others)
        if d > far then best, far = short, d end
        return far >= WordSigns.APART
    end
    local done = try()
    for i = 1, done and 0 or places do done = done or try{ [i] = 1 } or try{ [i] = -1 } end
    for i = 1, done and 0 or places do
        for j = i + 1, places do
            for _, side in ipairs{ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do done = done or try{ [i] = side[1], [j] = side[2] } end
        end
    end
    return best
end

function WordSigns.toForm(series)
    local t = {}
    for i, c in ipairs(series) do
        for j = 1, 2 do
            local v = math.max(-32768, math.min(32767, math.floor(c[j] * WordSigns.UNIT + 0.5)))
            t[#t + 1] = string.format("%04x", v % 65536)
        end
        if i == WordSigns.TERMS then break end
    end
    return WordSigns.PREFIX .. table.concat(t)
end

function WordSigns.fromForm(form)
    local h = type(form) == "string" and form:match("^" .. WordSigns.PREFIX .. "(%x+)$")
    if not h or #h % 8 ~= 0 or #h > WordSigns.TERMS * 8 then return nil end
    local out = {}
    for i = 1, #h, 8 do
        local c = {}
        for j = 0, 1 do
            local v = tonumber(h:sub(i + 4 * j, i + 4 * j + 3), 16)
            c[j + 1] = (v >= 32768 and v - 65536 or v) / WordSigns.UNIT
        end
        out[#out + 1] = c
    end
    return out
end

--- The 32 points all characters are compared by (apps/kos/magiccharset.lua).
function WordSigns.glyph(series) return MC.normalize(WordSigns.draw(series)) end

local function howText(how)
    local t = {}
    for _, k in ipairs{ "corners", "angle", "width", "terms" } do
        if how[k] and how[k] ~= WordSigns.HOW[k] then t[#t + 1] = k .. "=" .. how[k] end
    end
    for k = 1, WordSigns.TERMS do
        local v = how.strength and how.strength[k]
        if v and v ~= 100 then t[#t + 1] = k .. "=" .. v end
    end
    return table.concat(t, " ")
end

function WordSigns.readHow(text)
    local how = { strength = {} }
    for k, v in pairs(WordSigns.HOW) do how[k] = v end
    for k, v in tostring(text or ""):gmatch("(%w+)=(-?[%d%.]+)") do
        if tonumber(k) then how.strength[tonumber(k)] = tonumber(v) else how[k] = tonumber(v) end
    end
    return how
end

--- The character as an icon: black ink on nothing, as all of UniOS's icons.
function WordSigns.svg(series)
    local p = WordSigns.draw(series, 24 + 6 * #series)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(p) do x0, x1, y0, y1 = math.min(x0, q[1]), math.max(x1, q[1]), math.min(y0, q[2]), math.max(y1, q[2]) end
    local k, t = 20 / math.max(x1 - x0, y1 - y0), {}
    for i, q in ipairs(p) do t[i] = string.format("%.2f %.2f", 12 + k * (q[1] - (x0 + x1) / 2), 12 + k * (q[2] - (y0 + y1) / 2)) end
    return '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="M' .. table.concat(t, "L")
        .. '" fill="none" stroke="#000" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round"/></svg>'
end

--- The same as rings for a font: on a square of `em` units, `low` of them below the line of the letters. The line is cut into
-- pieces that turn less than a right angle, all the same way round, so where it crosses itself nothing becomes a hole.
function WordSigns.rings(series, em, low)
    local p = WordSigns.draw(series, 24 + 6 * #series)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(p) do x0, x1, y0, y1 = math.min(x0, q[1]), math.max(x1, q[1]), math.min(y0, q[2]), math.max(y1, q[2]) end
    local k = em * 20 / 24 / math.max(x1 - x0, y1 - y0, 1e-6)
    local way = {}
    for i, q in ipairs(p) do way[i] = { em / 2 + k * (q[1] - (x0 + x1) / 2), em - low - em / 2 - k * (q[2] - (y0 + y1) / 2) } end
    return WordSigns.pen(way, em * 0.6 / 24, em / 400)
end

--- What a round pen leaves on its way, as rings: way = { {x, y}, … }, half = half the pen's width, off = how far the straight
-- pieces may miss the way.
function WordSigns.pen(way, half, off, sides)
    local d = {}
    -- only the points that a straight line would miss by more
    local function keep(a, b)
        local dx, dy, worst, where = way[b][1] - way[a][1], way[b][2] - way[a][2], off, nil
        local len = math.sqrt(dx * dx + dy * dy)
        for i = a + 1, b - 1 do
            local x, y = way[i][1] - way[a][1], way[i][2] - way[a][2]
            local miss = len > 1 and math.abs(x * dy - y * dx) / len or math.sqrt(x * x + y * y)
            if miss > worst then worst, where = miss, i end
        end
        if where then keep(a, where) keep(where, b) else d[#d + 1] = way[b] end
    end
    d[1] = way[1]
    keep(1, #way)
    local out = {}
    local function add(points)
        local r, area, n = {}, 0, #points
        for i, q in ipairs(points) do
            local o = points[i % n + 1]
            area = area + q[1] * o[2] - o[1] * q[2]
        end
        for i = 1, n do
            local q = points[area > 0 and n + 1 - i or i]
            r[2 * i - 1], r[2 * i] = math.floor(q[1] + 0.5), math.floor(q[2] + 0.5)
        end
        out[#out + 1] = r
    end
    local function dot(q)
        local t, n = {}, sides or 8
        for i = 0, n - 1 do t[i + 1] = { q[1] + half * math.cos(i * 2 * math.pi / n), q[2] + half * math.sin(i * 2 * math.pi / n) } end
        add(t)
    end
    local at = 1
    dot(d[1])
    while at < #d do
        local first = math.atan2(d[at + 1][2] - d[at][2], d[at + 1][1] - d[at][1])
        local left, right, i, angle = {}, {}, at, first
        repeat
            local nx, ny = -math.sin(angle) * half, math.cos(angle) * half
            for j = i, i + 1 do
                left[#left + 1] = { d[j][1] + nx, d[j][2] + ny }
                right[#right + 1] = { d[j][1] - nx, d[j][2] - ny }
            end
            i = i + 1
            if i < #d then
                local last = angle
                angle = math.atan2(d[i + 1][2] - d[i][2], d[i + 1][1] - d[i][1])
                local function turn(a) return math.abs((a + math.pi) % (2 * math.pi) - math.pi) end
                if turn(angle - first) > 1.2 or turn(angle - last) > 0.5 then break end
            end
        until i >= #d
        for j = #right, 1, -1 do left[#left + 1] = right[j] end
        add(left)
        dot(d[i])
        at = i
    end
    return out
end

---------------------------------------------------------------- the words

local Words = {}
Words.__index = Words

local LOWER = {}
for up, low in ("ÄäÖöÜüÀàÈèÉéÌìÒòÙùÇç"):gmatch("([\194-\244][\128-\191]*)([\194-\244][\128-\191]*)") do LOWER[up] = low end
local function fold(word) return (tostring(word):lower():gsub("[\194-\244][\128-\191]*", LOWER)) end
WordSigns.fold = fold

function WordSigns.new(path, o)
    local self = setmetatable({ path = path, device = o and o.device or "this", words = {}, boards = {}, order = 0 }, Words)
    local f = path and io.open(path, "r")
    if f then
        for line in f:lines() do
            local ok, r = pcall(MC.decodeRecord, line)
            if ok and r and r.word then self:_load(r) elseif ok and r and r.kind == "keys" then self:_board(r) end
        end
        f:close()
    end
    return self
end

function Words:_load(r)
    if not r.retired then
        r.series = WordSigns.fromForm(r.form)
        if not r.series then return end
        r.even = WordSigns.even(r.series)
    end
    self.order = self.order + 1
    local had = self.words[fold(r.word)]
    r.order = had and not had.retired and not had.hidden and had.order or self.order
    self.words[fold(r.word)] = r
    return r
end

function Words:_append(r)
    r.addedAt, r.device = os.date("%Y-%m-%dT%H:%M:%S"), self.device
    self:_write(r)
    r = self:_load(r)
    if self.changed then self.changed(r) end -- the font grows with the words (apps/kos/iconfont.lua)
    return r
end

function Words:_write(r)
    local f = self.path and io.open(self.path, "a")
    if f then f:write(MC.encodeRecord(r), "\n") f:close() end
end

function Words:get(word)
    local r = self.words[fold(word)]
    return r and not r.retired and r or nil
end

function Words:_others(word)
    local t = {}
    for key, r in pairs(self.words) do if not r.retired and key ~= fold(word) then t[#t + 1] = r.even end end
    return t
end

-- Where the letters lie on the keyboard of a language, so that a word that was not typed yet has its line too.
function Words:_board(r)
    local keys = {}
    for c, x, y in r.keys:gmatch("(%S-)=([%d%.]+),([%d%.]+)") do keys[c] = { tonumber(x), tonumber(y) } end
    self.boards[r.lang] = { keys = keys, aspect = r.aspect, text = r.keys }
end

function Words:keepBoard(lang, keys, aspect)
    if not lang or not keys then return end
    local t = {}
    for c, q in pairs(keys) do t[#t + 1] = string.format("%s=%.3f,%.3f", c, q[1], q[2]) end
    table.sort(t)
    local had, text = self.boards[lang], table.concat(t, " ")
    if #t < 2 or had and had.text == text then return end
    local r = { kind = "keys", lang = lang, keys = text, aspect = aspect or 1, device = self.device }
    self:_board(r)
    self:_write(r)
end

--- The character of any word, also of one that was never typed: made from the keys of its language and kept, so that it
-- stays the same. It is not in the list until the word is typed. nil: a letter has no key, or the word no line.
function Words:icon(word)
    local r = self.words[fold(word)]
    if r then return not r.retired and r or nil end
    for lang, board in pairs(self.boards) do
        local path = {}
        for c in fold(word):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            if board.keys[c] then path[#path + 1] = board.keys[c] elseif c:find("[%w\194-\244]") then path = nil break end
        end
        local series = path and WordSigns.own({ path = path, aspect = board.aspect, keys = board.keys }, self:_others(word))
        if series then return self:_append({ word = word, form = WordSigns.toForm(series), kind = "word", lang = lang, hidden = true }) end
    end
end

function Words:typed(e)
    if not e or not e.word or e.word:find("[%c]") then return nil end
    self:keepBoard(e.lang, e.keys, e.aspect)
    local had = self.words[fold(e.word)]
    if had and had.hidden then
        return self:_append({ word = e.word, form = had.form, kind = "word", lang = e.lang, layout = e.layout })
    elseif had then return nil end
    local series = WordSigns.own(e, self:_others(e.word))
    return series and self:_append({ word = e.word, form = WordSigns.toForm(series), kind = "word", lang = e.lang, layout = e.layout })
end

function Words:drawn(word, points)
    local series = WordSigns.series(points)
    local had = self:get(word)
    if series then series = WordSigns.least(series, self:_others(word)) end
    return series and self:_append({ word = word, form = WordSigns.toForm(series), kind = "word", own = true,
        lang = had and had.lang, layout = had and had.layout })
end

--- Changes start from the line as it was first (base), so going back loses nothing.
function Words:change(word, how)
    local r = self:get(word)
    if not r then return nil end
    local base = r.base or r.form
    return self:_append({ word = r.word, form = WordSigns.toForm(WordSigns.changed(WordSigns.fromForm(base), how)), kind = "word",
        base = base, how = howText(how), own = true, lang = r.lang, layout = r.layout })
end

function Words:forget(word)
    local r = self:get(word)
    if r then self:_append({ word = r.word, kind = "word", retired = true }) end
    return r ~= nil
end

--- All words that were typed, drawn or changed, the newest first.
function Words:list()
    local t = {}
    for _, r in pairs(self.words) do if not r.retired and not r.hidden then t[#t + 1] = r end end
    table.sort(t, function(a, b) return a.order > b.order end)
    return t
end

--- The words whose characters are nearest to a line, wherever it was drawn, however large and somewhat turned:
-- { { word =, record =, distance =, angle = }, … }. The drawing's own terms are the only thing looked at.
function Words:find(points, n)
    local series, out = WordSigns.series(points), {}
    if not series then return out end
    for _, r in pairs(self.words) do
        if not r.retired then
            local d, shape, angle = WordSigns.distance(series, r.even)
            if shape <= WordSigns.NEAR then out[#out + 1] = { word = r.word, record = r, distance = d, shape = shape, angle = angle } end
        end
    end
    table.sort(out, function(a, b) if a.distance ~= b.distance then return a.distance < b.distance end return a.word < b.word end)
    for i = #out, (n or 4) + 1, -1 do out[i] = nil end
    return out
end

return WordSigns
