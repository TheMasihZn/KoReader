-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Letters: a written formula as lines that can be chosen and stretched (functions/letters.function). Plain Lua; test: tests/kos/letterstest.lua.

masih, 2026-12-30: the size of the font makes a group, so changing one changes the others; what has the same height or the same width is a group too, and
a lasso makes any other. The lasso goes by the edges of what is drawn, never by the ground around it.

    local doc = Letters.read(text)          the format of motto.txt (tools/motto.py in IntellijCommunityAndroid), one stroke a line, between tabs:
                                            name, width of the pen (0: a filled shape), how much of the ink, path with M C L Z
                                            and, when this wrote it: number of the letter, size. Without them strokes of one name and pen in a row are a letter.
                                            "outline <px> 0" = how wide the burning line around the letters is. nil: the text is damaged
    Letters.write(doc)                      back to that text
    Letters.set(text, glyph, plain)         typed text as letters, line below line, each in the middle; _{} and ^{} are smaller, below a \lim they stand
                                            under it. glyph(word) = { wide =, { x, y, … }, … }: shapes with 100 to the em, y down, 0 on the line
    doc[i] = { name =, size =, { pen =, ink =, ops = "MC", x, y, … }, … }
    Letters.box(doc, set)                   x0, y0, x1, y1 of what the ink covers; set = { [i] = true }, all when left out
    Letters.at(doc, x, y, near)             the letter there, or nil
    Letters.group(doc, i, kind)             the set of `kind` that i is in: Letters.KINDS = row, column, size, letter
    Letters.lasso(doc, points)              the set of letters of whose line at least half lies inside { x, y, … }
    Letters.stretch(doc, set, x, y, fx, fy) stretches from the point x, y, which stays
    Letters.svg(doc, w, h, view, more, set) picture; view = { x =, y =, scale = }; more = pixels that every line is wider on each side
]]

local Letters = { KINDS = { "row", "column", "size", "letter" }, INDEX = 0.6 }

local max, min, abs, sqrt, huge = math.max, math.min, math.abs, math.sqrt, math.huge
local COUNT = { M = 2, L = 2, C = 6, Z = 0 }

---------------------------------------------------------------- the file

local function stroke(pen, ink, path)
    local s, need = { pen = pen, ink = ink }, 0
    local ops = {}
    for word in path:gmatch("%S+") do
        if COUNT[word] then
            if need ~= 0 or (#ops == 0 and word ~= "M") then return nil end
            ops[#ops + 1], need = word, COUNT[word]
        else
            local v = tonumber(word)
            if not v or v ~= v or abs(v) > 1e6 or need == 0 then return nil end
            s[#s + 1], need = v, need - 1
        end
    end
    s.ops = table.concat(ops)
    return need == 0 and #ops > 1 and s or nil
end

function Letters.read(text)
    local doc, number, one = {}, nil, nil
    for line in (text or ""):gmatch("[^\r\n]+") do
        local name, pen, ink, rest = line:match("^([^\t]+)\t([%d.]+)\t([%d.]+)\t?(.*)$")
        pen, ink = tonumber(pen), tonumber(ink)
        if not pen or not ink then return nil end
        if name == "outline" and rest == "" then doc.outline = max(1, math.floor(pen))
        else
            local path, id, size = rest:match("^([^\t]*)\t(%d+)\t([%d.]+)$")
            local s = stroke(pen, ink, path or rest)
            if not s then return nil end
            if not one or one.name ~= name or id ~= number or (not id and one.size ~= pen) then
                one = { name = name, size = tonumber(size) or pen }
                doc[#doc + 1] = one
            end
            number = id
            one[#one + 1] = s
        end
    end
    return #doc > 0 and doc or nil
end

local function num(v) return (("%.2f"):format(v):gsub("%.?0+$", ""):gsub("^%-0$", "0")) end

local function path(s, turn)
    local out, at = {}, 0
    for op in s.ops:gmatch(".") do
        out[#out + 1] = op
        for _ = 1, COUNT[op], 2 do
            local x, y = s[at + 1], s[at + 2]
            if turn then x, y = turn(x, y) end
            out[#out + 1], out[#out + 2] = num(x), num(y)
            at = at + 2
        end
    end
    return table.concat(out, " ")
end

function Letters.write(doc)
    local out = { doc.outline and ("outline\t%d\t0\t"):format(doc.outline) or nil }
    for i, l in ipairs(doc) do
        for _, s in ipairs(l) do
            out[#out + 1] = table.concat({ l.name, num(s.pen), num(s.ink), path(s), i, num(l.size) }, "\t")
        end
    end
    return table.concat(out, "\n") .. "\n"
end

---------------------------------------------------------------- typed text

--- { { text, "line" | "below" | "above" }, … }; what is inside other brackets stays together.
local function pieces(line)
    local out, from, i, depth = {}, 1, 1, 0
    local function put(to) if to >= from then out[#out + 1] = { line:sub(from, to), "line" } end end
    while i <= #line do
        local c = line:sub(i, i)
        if c == "\\" then i = i + 1
        elseif c == "{" then depth = depth + 1
        elseif c == "}" then depth = depth - 1
        elseif depth == 0 and (c == "_" or c == "^") and i > 1 and i < #line then
            put(i - 1)
            local inner = line:match("^%b{}", i + 1)
            local last = inner and i + #inner or i + #(line:match("^\\%a+", i + 1) or line:match("^[%z\1-\127\194-\244][\128-\191]*", i + 1) or "x")
            out[#out + 1] = { inner and inner:sub(2, -2) or line:sub(i + 1, last), c == "_" and "below" or "above" }
            i, from = last, last + 1
        end
        i = i + 1
    end
    put(#line)
    return out
end

local function joined(word) return word:find("[\216-\219][\128-\191]") end -- Arabic letters belong together

--- The words of a line from left to right as they are seen; a word whose letters don't join is given letter by letter.
local function words(text)
    local all, right = {}, joined(text)
    for gap, word in text:gmatch("(%s*)(%S+)") do
        local one = { gap = #gap }
        if joined(word) then one[1] = word else
            for c in word:gmatch("[%z\1-\127\194-\244][\128-\191]*") do one[#one + 1] = c end
        end
        one.left = right and not joined(word)
        all[#all + 1] = one
    end
    if not right then return all end
    local out, i = {}, #all -- right to left, but words of the other direction keep their order among each other
    while i >= 1 do
        local j = i
        while all[i].left and j > 1 and all[j - 1].left do j = j - 1 end
        for k = j, i do out[#out + 1] = { gap = k > j and all[k].gap or i < #all and all[i + 1].gap or 0, unpack(all[k]) } end
        i = j - 1
    end
    return out
end

function Letters.set(text, glyph, plain)
    local doc, top = {}, 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local first, x, low, high, after = #doc + 1, 0, 0, 0, 0
        local before -- the piece before this one: from, to, was it a limit
        for _, p in ipairs(pieces(line)) do
            local f = p[2] == "line" and 1 or Letters.INDEX
            local from, start = #doc + 1, x
            for _, word in ipairs(words(plain(p[1]))) do
                x = x + word.gap * 30 * f
                for _, c in ipairs(word) do
                    local g = glyph(c)
                    local l = { name = c, size = 100 * f }
                    for _, ring in ipairs(g) do
                        local s = { pen = 0, ink = 1, ops = "M" .. ("L"):rep(#ring / 2 - 1) .. "Z" }
                        for i = 1, #ring, 2 do s[i], s[i + 1] = x + ring[i] * f, ring[i + 1] * f end
                        l[#l + 1] = s
                    end
                    if #l > 0 then doc[#doc + 1] = l end
                    x = x + g.wide * f
                end
            end
            if p[2] == "line" then
                x = x + #p[1]:match("%s*$") * 30
                before = { from = start, to = x, limit = p[1]:match("\\lim%s*$") or p[1]:match("^%s*lim$") or p[1]:match("%slim$") }
            else
                local dx, dy = 0, p[2] == "above" and -45 or 20
                if p[2] == "below" and before and before.limit then
                    dx, dy = (before.from + before.to) / 2 - (start + x) / 2, 80
                    x = max(before.to, x + dx)
                    if start + dx < 0 then after = max(after, -(start + dx)) end
                end
                for i = from, #doc do for _, s in ipairs(doc[i]) do for j = 1, #s, 2 do s[j], s[j + 1] = s[j] + dx, s[j + 1] + dy end end end
            end
        end
        if #doc >= first then
            local set = {}
            for i = first, #doc do set[i] = true end
            local x0, y0, x1, y1 = Letters.box(doc, set)
            low, high = min(y0, -70), max(y1, 20)
            local dx, dy = -(x0 + x1) / 2, top - low
            for i = first, #doc do for _, s in ipairs(doc[i]) do for j = 1, #s, 2 do s[j], s[j + 1] = s[j] + dx, s[j + 1] + dy end end end
            top = top + high - low + 30
        else top = top + 60 end
    end
    return #doc > 0 and doc or nil
end

---------------------------------------------------------------- where things are

--- Calls see(x, y) for points on the line of a letter, close to each other.
local function points(l, see)
    for _, s in ipairs(l) do
        local at, x, y, bx, by = 0, 0, 0, 0, 0
        local function straight(tx, ty)
            for i = 1, 4 do see(x + (tx - x) * i / 4, y + (ty - y) * i / 4) end
            x, y = tx, ty
        end
        for op in s.ops:gmatch(".") do
            if op == "M" then x, y = s[at + 1], s[at + 2] bx, by = x, y see(x, y)
            elseif op == "L" then straight(s[at + 1], s[at + 2])
            elseif op == "Z" then straight(bx, by)
            else
                local a, b, c, d, e, f = s[at + 1], s[at + 2], s[at + 3], s[at + 4], s[at + 5], s[at + 6]
                for i = 1, 8 do
                    local t = i / 8
                    local u = 1 - t
                    see(u ^ 3 * x + 3 * u * u * t * a + 3 * u * t * t * c + t ^ 3 * e, u ^ 3 * y + 3 * u * u * t * b + 3 * u * t * t * d + t ^ 3 * f)
                end
                x, y = e, f
            end
            at = at + COUNT[op]
        end
    end
end

function Letters.box(doc, set)
    local x0, y0, x1, y1 = huge, huge, -huge, -huge
    for i, l in ipairs(doc) do
        if not set or set[i] then
            local pen = 0
            for _, s in ipairs(l) do pen = max(pen, s.pen / 2) end
            points(l, function(x, y) x0, y0, x1, y1 = min(x0, x - pen), min(y0, y - pen), max(x1, x + pen), max(y1, y + pen) end)
        end
    end
    return x0, y0, x1, y1
end

function Letters.at(doc, x, y, near)
    local best, found = near, nil
    for i, l in ipairs(doc) do
        local pen, d = 0, huge
        for _, s in ipairs(l) do pen = max(pen, s.pen / 2) end
        points(l, function(px, py) d = min(d, sqrt((px - x) ^ 2 + (py - y) ^ 2)) end)
        if d - pen < best then best, found = d - pen, i end
    end
    return found
end

local function same(a, b) return abs(a - b) <= 0.02 * max(a, b) end

function Letters.group(doc, i, kind)
    local set = { [i] = true }
    if kind == "letter" then return set end
    local box = {}
    for j = 1, #doc do box[j] = { Letters.box(doc, { [j] = true }) } end
    if kind == "size" then
        for j, l in ipairs(doc) do if same(l.size, doc[i].size) then set[j] = true end end
    elseif kind == "column" then -- above and below it, by at least half of the narrower one
        local a = box[i]
        for j, b in ipairs(box) do
            if min(a[3], b[3]) - max(a[1], b[1]) >= 0.5 * min(a[3] - a[1], b[3] - b[1]) then set[j] = true end
        end
    else -- a row: the same size, and side by side with one that is in it
        local todo = { i }
        while #todo > 0 do
            local a = table.remove(todo)
            for j, b in ipairs(box) do
                if not set[j] and same(doc[j].size, doc[a].size) and min(box[a][4], b[4]) > max(box[a][2], b[2]) then
                    set[j] = true
                    todo[#todo + 1] = j
                end
            end
        end
    end
    return set
end

function Letters.lasso(doc, ring)
    local n, set = #ring / 2, {}
    if n < 3 then return set end
    local function inside(x, y)
        local yes, bx, by = false, ring[2 * n - 1], ring[2 * n]
        for i = 1, 2 * n, 2 do
            local ax, ay = ring[i], ring[i + 1]
            if (ay > y) ~= (by > y) and x < (bx - ax) * (y - ay) / (by - ay) + ax then yes = not yes end
            bx, by = ax, ay
        end
        return yes
    end
    for i, l in ipairs(doc) do
        local all, hit = 0, 0
        points(l, function(x, y) all = all + 1 if inside(x, y) then hit = hit + 1 end end)
        if hit * 2 >= all then set[i] = true end
    end
    return set
end

function Letters.stretch(doc, set, x, y, fx, fy)
    local f = sqrt(fx * fy)
    for i, l in ipairs(doc) do
        if set[i] then
            l.size = l.size * f
            for _, s in ipairs(l) do
                s.pen = s.pen * f
                for j = 1, #s, 2 do s[j], s[j + 1] = x + (s[j] - x) * fx, y + (s[j + 1] - y) * fy end
            end
        end
    end
end

---------------------------------------------------------------- the picture

function Letters.svg(doc, w, h, view, more, set)
    local out = { ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">'):format(w, h, w, h),
        '<g stroke="#000000" stroke-linecap="round" stroke-linejoin="round">' }
    local function turn(x, y) return x * view.scale + view.x, y * view.scale + view.y end
    for i, l in ipairs(doc) do
        if not set or set[i] then
            local shape = {} -- the rings of a filled letter belong together: one is the hole of the other
            for _, s in ipairs(l) do
                if s.pen == 0 then shape[#shape + 1] = path(s, turn)
                else
                    out[#out + 1] = ('<path fill="none" stroke-width="%s" stroke-opacity="%s" d="%s"/>'):format(
                        num(s.pen * view.scale + 2 * (more or 0)), num(s.ink), path(s, turn))
                end
            end
            if #shape > 0 then
                out[#out + 1] = ('<path fill="#000000" stroke-width="%s" d="%s"/>'):format(num(2 * (more or 0)), table.concat(shape, " "))
            end
        end
    end
    out[#out + 1] = "</g></svg>"
    return table.concat(out, "\n")
end

return Letters
