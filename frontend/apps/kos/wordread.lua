-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Reads the characters of words (apps/kos/wordsigns.lua) from the pixels of a picture. The same series that draws a character
reads it: every known one is drawn from its terms and laid over the pixels, and the one that covers them best is the word.

    attention   a character is one line, so its pixels hang together: WordRead.shapes finds each such group and the smallest
                box around it, wherever it lies in the picture and however much is empty around it
    compare     both boxes made equally large; the mean way from the drawn line to the pixels and from the pixels to the line,
                for some angles. Where the line begins doesn't matter: pixels don't tell the order
    terms       the drawn line pulled onto the pixels a few times and turned into its series again: the character's own
                terms as it stands in the picture, with the order of the strokes from the known one

    WordRead.shapes(w, h, dark)             dark(x, y) -> true for ink, x = 0 … w - 1; -> { { x0, y0, x1, y1, n, xs, ys }, … }
    WordRead.read(words, shape, n)          -> { { word =, distance =, angle = }, … }, the nearest first
    WordRead.series(shape, known, angle)    -> the terms of the picture's character
    WordRead.page(words, w, h, dark, step)  -> { { word =, distance =, box = }, … } in reading order; step(done, all) after each
    WordRead.ink(w, h, grey)                -> dark for shapes and page, from grey(x, y) = 0 … 255: the paper is what there is more of
    WordRead.text(page)                     -> the words as lines of text, "?" for one or more that are none of them
Pure Lua: tests/kos/wordreadtest.lua.
]]

local WordSigns = require("apps/kos/wordsigns")

local WordRead = {
    GRID = 48, POINTS = 72, SMALLEST = 12,
    NEAR = 0.035,                               -- mean distance in parts of the box that still counts as the character
    ANGLES = { 0, -7, 7, -14, 14, -21, 21, -28, 28, -36, 36, -45, 45 },
}

---------------------------------------------------------------- attention

function WordRead.shapes(w, h, dark)
    local seen, out = {}, {}
    for y = 0, h - 1 do for x = 0, w - 1 do
        local at = y * w + x
        if not seen[at] and dark(x, y) then
            local s = { x0 = x, y0 = y, x1 = x, y1 = y, n = 0, xs = {}, ys = {}, edge = 0 }
            local todo = { at }
            seen[at] = true
            while #todo > 0 do
                local a = table.remove(todo)
                local px, py = a % w, math.floor(a / w)
                s.n = s.n + 1
                s.xs[s.n], s.ys[s.n] = px, py
                s.x0, s.x1, s.y0, s.y1 = math.min(s.x0, px), math.max(s.x1, px), math.min(s.y0, py), math.max(s.y1, py)
                local border = false
                for dy = -1, 1 do for dx = -1, 1 do
                    local nx, ny = px + dx, py + dy
                    if nx >= 0 and ny >= 0 and nx < w and ny < h and dark(nx, ny) then
                        local b = ny * w + nx
                        if not seen[b] then seen[b] = true todo[#todo + 1] = b end
                    elseif dx == 0 or dy == 0 then border = true end
                end end
                if border then s.edge = s.edge + 1 end
            end
            if s.n >= WordRead.SMALLEST then
                s.pen = math.max(1, 2 * s.n / s.edge) -- how wide the line is
                out[#out + 1] = s
            end
        end
    end end
    return out
end

--- Ink and paper apart where the two groups of greys differ most (Otsu); light ink on a dark ground is ink as well.
function WordRead.ink(w, h, grey)
    local count, value, sum = {}, {}, 0
    for v = 0, 255 do count[v] = 0 end
    for y = 0, h - 1 do for x = 0, w - 1 do
        local v = grey(x, y)
        value[y * w + x], count[v], sum = v, count[v] + 1, sum + v
    end end
    local n, below, part, best, limit = w * h, 0, 0, 0, -1
    for v = 0, 254 do
        below, part = below + count[v], part + v * count[v]
        if below > 0 and below < n then
            local d = below * (n - below) * (part / below - (sum - part) / (n - below)) ^ 2
            if d > best then best, limit = d, v end
        end
    end
    below = 0
    for v = 0, limit do below = below + count[v] end
    local dark = below <= n / 2
    return function(x, y) return limit >= 0 and (value[y * w + x] <= limit) == dark end
end

---------------------------------------------------------------- compare

-- Points around the middle of their box, whose larger side is 1.
local function boxed(p, inset)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(p) do x0, x1, y0, y1 = math.min(x0, q[1]), math.max(x1, q[1]), math.min(y0, q[2]), math.max(y1, q[2]) end
    local size = math.max(1e-6, math.max(x1 - x0, y1 - y0) - (inset or 0))
    for _, q in ipairs(p) do q[1], q[2] = (q[1] - (x0 + x1) / 2) / size, (q[2] - (y0 + y1) / 2) / size end
    return p
end

local function turned(p, angle)
    local c, s, out = math.cos(angle), math.sin(angle), {}
    for i, q in ipairs(p) do out[i] = { q[1] * c - q[2] * s, q[1] * s + q[2] * c } end
    return boxed(out)
end

-- The picture as at most 160 points, and a grid that tells how far each place is from the ink.
local function prepare(shape)
    if shape.grid then return end
    local p = {}
    local step = math.max(1, math.floor(shape.n / 1500))
    for i = 1, shape.n, step do p[#p + 1] = { shape.xs[i], shape.ys[i] } end
    p[#p + 1], p[#p + 2] = { shape.x0, shape.y0 }, { shape.x1, shape.y1 } -- the exact box
    boxed(p, shape.pen - 1)
    p[#p], p[#p - 1] = nil, nil
    local G = WordRead.GRID
    local grid, far = {}, 9
    for i = 0, (G + 1) * (G + 1) - 1 do grid[i] = far end
    local function cell(v) return math.max(0, math.min(G, math.floor((v / 1.2 + 0.5) * G + 0.5))) end
    for _, q in ipairs(p) do grid[cell(q[2]) * (G + 1) + cell(q[1])] = 0 end
    local a, b = 1.2 / G, 1.2 / G * math.sqrt(2)
    local function pass(from, to, d)
        for y = from, to, d do for x = from, to, d do
            local i = y * (G + 1) + x
            local v = grid[i]
            if y ~= from then
                v = math.min(v, grid[i - d * (G + 1)] + a)
                if x ~= from then v = math.min(v, grid[i - d * (G + 1) - d] + b) end
                if x ~= to then v = math.min(v, grid[i - d * (G + 1) + d] + b) end
            end
            if x ~= from then v = math.min(v, grid[i - d] + a) end
            grid[i] = v
        end end
    end
    pass(0, G, 1) pass(G, 0, -1)
    shape.grid, shape.cell, shape.points = grid, cell, {}
    local each = math.max(1, #p / 160)
    for i = 1, #p, each do shape.points[#shape.points + 1] = p[math.floor(i)] end
end

local function there(shape, p) -- from the line to the ink
    local sum, G = 0, WordRead.GRID + 1
    for _, q in ipairs(p) do sum = sum + shape.grid[shape.cell(q[2]) * G + shape.cell(q[1])] end
    return sum / #p
end

local function back(shape, p) -- from the ink to the line
    local sum = 0
    for _, q in ipairs(shape.points) do
        local d = math.huge
        for _, r in ipairs(p) do
            local x, y = q[1] - r[1], q[2] - r[2]
            d = math.min(d, x * x + y * y)
        end
        sum = sum + math.sqrt(d)
    end
    return sum / #shape.points
end

function WordRead.read(words, shape, n)
    prepare(shape)
    local first = {}
    for _, r in ipairs(words:list()) do
        local line = WordSigns.draw(r.series, WordRead.POINTS)
        for _, a in ipairs(WordRead.ANGLES) do
            local p = turned(line, math.rad(a))
            first[#first + 1] = { word = r.word, record = r, angle = a, p = p, d = there(shape, p) + 0.0002 * math.abs(a) }
        end
    end
    table.sort(first, function(a, b) return a.d < b.d end)
    -- the way back is slower: only for those whose line lies in the ink
    local best = {}
    for i = 1, math.min(#first, 150) do
        local f = first[i]
        local d = (f.d + back(shape, f.p)) / 2
        local b = best[f.word]
        if not b or d < b.distance then best[f.word] = { word = f.word, record = f.record, angle = f.angle, distance = d } end
    end
    local out = {}
    for _, b in pairs(best) do out[#out + 1] = b end
    table.sort(out, function(a, b) if a.distance ~= b.distance then return a.distance < b.distance end return a.word < b.word end)
    for i = #out, (n or 4) + 1, -1 do out[i] = nil end
    return out
end

function WordRead.series(shape, known, angle)
    prepare(shape)
    local p = turned(WordSigns.draw(known, 96), math.rad(angle or 0))
    for _ = 1, 6 do
        local sum = {}
        for i = 1, #p do sum[i] = { 0, 0, 0 } end
        for _, q in ipairs(shape.points) do
            local d, at = math.huge, 1
            for i, r in ipairs(p) do
                local v = (q[1] - r[1]) ^ 2 + (q[2] - r[2]) ^ 2
                if v < d then d, at = v, i end
            end
            sum[at][1], sum[at][2], sum[at][3] = sum[at][1] + q[1], sum[at][2] + q[2], sum[at][3] + 1
        end
        for i, s in ipairs(sum) do
            if s[3] > 0 then p[i] = { (p[i][1] + s[1] / s[3]) / 2, (p[i][2] + s[2] / s[3]) / 2 } end
        end
        local series = WordSigns.series(p) -- smooth again: only as many terms as the known one has
        for k = #series, #known + 1, -1 do series[k] = nil end
        if _ == 6 then return series end
    end
end

function WordRead.page(words, w, h, dark, step)
    local shapes, out, largest = {}, {}, 0
    local all = WordRead.shapes(w, h, dark)
    local function side(s) return math.max(s.x1 - s.x0, s.y1 - s.y0) end
    for _, s in ipairs(all) do largest = math.max(largest, side(s)) end
    for _, s in ipairs(all) do if side(s) >= largest / 20 then shapes[#shapes + 1] = s end end -- not dust
    -- in lines, the highest shapes first: another one belongs to a line when they share half the height of the lower one
    table.sort(shapes, function(a, b) return a.y1 - a.y0 > b.y1 - b.y0 end)
    local lines = {}
    for _, s in ipairs(shapes) do
        local into
        for _, l in ipairs(lines) do
            if math.min(l.y1, s.y1) - math.max(l.y0, s.y0) + 1 >= (s.y1 - s.y0) / 2 then into = l break end
        end
        if into then into[#into + 1] = s else lines[#lines + 1] = { s, y0 = s.y0, y1 = s.y1 } end
    end
    table.sort(lines, function(a, b) return a.y0 + a.y1 < b.y0 + b.y1 end)
    for at, l in ipairs(lines) do
        table.sort(l, function(a, b) return a.x0 < b.x0 end)
        for _, s in ipairs(l) do
            local hit = WordRead.read(words, s, 1)[1]
            local known = hit and hit.distance <= WordRead.NEAR
            out[#out + 1] = { word = known and hit.word or nil, distance = hit and hit.distance, angle = hit and hit.angle, box = s, line = at }
            if step then step(#out, #shapes) end
        end
    end
    return out
end

function WordRead.text(page)
    local t, last = {}, nil
    for i, hit in ipairs(page) do
        local new = i > 1 and hit.line ~= page[i - 1].line
        if new then t[#t + 1] = "\n" elseif last and hit.word then t[#t + 1] = " " elseif last and last ~= "?" then t[#t + 1] = " " end
        if new or hit.word or last ~= "?" then t[#t + 1] = hit.word or "?" end -- several unknown ones side by side are one "?"
        last = hit.word or "?"
    end
    return table.concat(t)
end

return WordRead
