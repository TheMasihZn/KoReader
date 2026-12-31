-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
magicCharset in Lua: the same personal stroke alphabet as TheMasihZn/magicCharset (Python), line for line,
so both read and write one alphabet file (magic.jsonl) and compute the same forms ("s1:" + 32 points as hex).

One stroke (pen down to pen up) = one character. Enrol a character by drawing it three times (like a
signature lock), then say what it means: text ("a", "hello"), an operator ("op:join") or a command
("cmd:open gemma"). The algebra is closed: every operation takes glyphs and gives a glyph.

    local MC = require("apps/kos/magiccharset")
    local g = MC.normalize(points)                 -- points = { {x, y}, ... } -> 32 {x, y} in 0..255
    MC.toForm(g), MC.fromForm(form), MC.distance(a, b)
    MC.reverse(a) MC.mirror(a) MC.flip(a) MC.turn(a) MC.join(a, b) MC.blend(a, b)
    local A = MC.Alphabet.new(path, { device = "fold", primary = true, online = true })
    A:enroll({ stroke1, stroke2, stroke3 }, { "o" })  -> record | nil, why
    A:recognize(glyph)                                -> record | nil, distance
    A:apply("join", item1, item2)                     -> item (a known character, or an unnamed glyph)
    A:run({ id, id, id })                             -> items (postfix program; output = a program)
    A:actions(items)                                  -> { "cmd:open gemma", "o" }
]]

local MC = { N = 32, U32 = 0xFFFFFFFF, PREFIX = "s1:", SPREAD_MAX = 0.25, TOL_MIN = 0.06, TOL_MAX = 0.25 }
local N = MC.N

local function rnd(x) return math.floor(x + 0.5) end
local function hypot(a, b) return math.sqrt(a * a + b * b) end

---------------------------------------------------------------- shape

function MC.resample(points, n)
    n = n or N
    local pts = {}
    for i, p in ipairs(points or {}) do pts[i] = { p[1] + 0.0, p[2] + 0.0 } end
    local out = {}
    if #pts == 0 then for i = 1, n do out[i] = { 0.0, 0.0 } end return out end
    local length = 0.0
    for i = 2, #pts do length = length + hypot(pts[i][1] - pts[i - 1][1], pts[i][2] - pts[i - 1][2]) end
    if length == 0 then for i = 1, n do out[i] = { pts[1][1], pts[1][2] } end return out end
    local step = length / (n - 1)
    out[1] = { pts[1][1], pts[1][2] }
    local acc, prev, i = 0.0, pts[1], 2
    while i <= #pts do
        local cur = pts[i]
        local d = hypot(cur[1] - prev[1], cur[2] - prev[2])
        if d > 0 and acc + d >= step then
            local t = (step - acc) / d
            local q = { prev[1] + t * (cur[1] - prev[1]), prev[2] + t * (cur[2] - prev[2]) }
            out[#out + 1] = q
            prev, acc = q, 0.0
            if #out == n then break end
        else
            acc = acc + d
            prev = cur
            i = i + 1
        end
    end
    while #out < n do out[#out + 1] = { pts[#pts][1], pts[#pts][2] } end
    return out
end

function MC.fit(p)
    local minx, miny, maxx, maxy = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(p) do
        minx, maxx = math.min(minx, q[1]), math.max(maxx, q[1])
        miny, maxy = math.min(miny, q[2]), math.max(maxy, q[2])
    end
    local w, h = maxx - minx, maxy - miny
    local s = math.max(w, h)
    local out = {}
    if s == 0 then for i = 1, #p do out[i] = { 128, 128 } end return out end
    local ox, oy = (s - w) / 2, (s - h) / 2
    for i, q in ipairs(p) do
        out[i] = { rnd((q[1] - minx + ox) / s * 255), rnd((q[2] - miny + oy) / s * 255) }
    end
    return out
end

function MC.normalize(points) return MC.fit(MC.resample(points)) end

function MC.toForm(g)
    local t = {}
    for i, q in ipairs(g) do t[i] = string.format("%02x%02x", q[1], q[2]) end
    return MC.PREFIX .. table.concat(t)
end

function MC.fromForm(form)
    if type(form) ~= "string" or form:sub(1, #MC.PREFIX) ~= MC.PREFIX then return nil, "not a stroke form" end
    local h = form:sub(#MC.PREFIX + 1)
    if #h ~= N * 4 then return nil, "a stroke form holds " .. N .. " points" end
    local g = {}
    for i = 1, #h, 4 do g[#g + 1] = { tonumber(h:sub(i, i + 1), 16), tonumber(h:sub(i + 2, i + 3), 16) } end
    return g
end

function MC.distance(a, b)
    local s = 0.0
    for i = 1, #a do s = s + hypot(a[i][1] - b[i][1], a[i][2] - b[i][2]) end
    return s / #a / 255
end

function MC.same(a, b)
    for i = 1, #a do if a[i][1] ~= b[i][1] or a[i][2] ~= b[i][2] then return false end end
    return #a == #b
end

--- The shape as 32 colours, for a picture of the screen to hold it whole: red = x, green = y, blue = how far along
-- the stroke. Drawn as 32 cells from left to right, it can be read back from the picture.
function MC.toColors(g)
    local out = {}
    for i, q in ipairs(g) do out[i] = { q[1], q[2], (i - 1) * 8 } end
    return out
end

function MC.fromColors(cells)
    local g = {}
    for _, c in ipairs(cells) do g[math.floor(c[3] / 8 + 0.5) + 1] = { c[1], c[2] } end
    return g
end

---------------------------------------------------------------- algebra: glyph -> glyph

function MC.reverse(a)
    local o = {}
    for i = #a, 1, -1 do o[#o + 1] = { a[i][1], a[i][2] } end
    return o
end
local function map(a, f) local o = {} for i, q in ipairs(a) do o[i] = f(q[1], q[2]) end return o end
function MC.mirror(a) return MC.fit(map(a, function(x, y) return { 255 - x, y } end)) end
function MC.flip(a) return MC.fit(map(a, function(x, y) return { x, 255 - y } end)) end
function MC.turn(a) return MC.fit(map(a, function(x, y) return { 255 - y, x } end)) end
function MC.join(a, b)
    local dx, dy = a[#a][1] - b[1][1], a[#a][2] - b[1][2]
    local p = {}
    for i, q in ipairs(a) do p[i] = { q[1], q[2] } end
    for i = 2, #b do p[#p + 1] = { b[i][1] + dx, b[i][2] + dy } end
    return MC.normalize(p)
end
function MC.blend(a, b)
    local p = {}
    for i = 1, #a do p[i] = { (a[i][1] + b[i][1]) / 2, (a[i][2] + b[i][2]) / 2 } end
    return MC.fit(p)
end

MC.OPS = { reverse = 1, mirror = 1, flip = 1, turn = 1, join = 2, blend = 2 }

---------------------------------------------------------------- tiny JSON for the alphabet lines

local function jstr(s)
    return '"' .. tostring(s):gsub('[%c"\\]', function(c)
        local m = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
        return m[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

function MC.encodeRecord(r)
    local keys = { "id", "word", "form", "kind", "meaning", "tolerance", "samples", "temp", "replaces", "retired", "base", "how", "own",
        "lang", "layout", "aspect", "keys", "hidden", "letter", "line", "raw", "wide", "high", "soft", "at", "addedAt", "device" }
    local parts = {}
    for _, k in ipairs(keys) do
        local v = r[k]
        if v ~= nil then
            local s
            if type(v) == "table" then
                local t = {}
                for i, x in ipairs(v) do t[i] = jstr(x) end
                s = "[" .. table.concat(t, ", ") .. "]"
            elseif type(v) == "string" then s = jstr(v)
            elseif type(v) == "boolean" then s = tostring(v)
            elseif v == math.floor(v) then s = string.format("%d", v)
            else s = string.format("%.4g", v) end
            parts[#parts + 1] = jstr(k) .. ": " .. s
        end
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

--- Reads one line written by either side (flat object: numbers, strings, booleans, arrays of strings).
function MC.decodeRecord(line)
    local pos, r = 1, {}
    local function ws() pos = line:find("[^%s]", pos) or #line + 1 end
    local function str()
        local out, i = {}, pos + 1
        while true do
            local c = line:sub(i, i)
            if c == "" then error("unterminated string") end
            if c == '"' then pos = i + 1 break end
            if c == "\\" then
                local e = line:sub(i + 1, i + 1)
                if e == "u" then
                    local cp = tonumber(line:sub(i + 2, i + 5), 16)
                    if cp >= 0xD800 and cp <= 0xDBFF and line:sub(i + 6, i + 7) == "\\u" then
                        local lo = tonumber(line:sub(i + 8, i + 11), 16)
                        cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                        i = i + 6
                    end
                    if cp < 0x80 then out[#out + 1] = string.char(cp)
                    elseif cp < 0x800 then out[#out + 1] = string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
                    elseif cp < 0x10000 then out[#out + 1] = string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
                    else out[#out + 1] = string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64, 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64) end
                    i = i + 6
                else
                    out[#out + 1] = ({ n = "\n", r = "\r", t = "\t", b = "\b", f = "\f" })[e] or e
                    i = i + 2
                end
            else
                out[#out + 1] = c
                i = i + 1
            end
        end
        return table.concat(out)
    end
    local function value()
        ws()
        local c = line:sub(pos, pos)
        if c == '"' then return str() end
        if c == "[" then
            pos = pos + 1
            local arr = {}
            ws()
            if line:sub(pos, pos) == "]" then pos = pos + 1 return arr end
            while true do
                arr[#arr + 1] = value()
                ws()
                local d = line:sub(pos, pos)
                pos = pos + 1
                if d == "]" then return arr end
            end
        end
        if line:sub(pos, pos + 3) == "true" then pos = pos + 4 return true end
        if line:sub(pos, pos + 4) == "false" then pos = pos + 5 return false end
        local num = line:match("^-?[%d%.eE+-]+", pos)
        pos = pos + #num
        return tonumber(num)
    end
    ws()
    if line:sub(pos, pos) ~= "{" then return nil end
    pos = pos + 1
    while true do
        ws()
        if line:sub(pos, pos) == "}" then break end
        local k = str()
        ws(); pos = pos + 1 -- :
        r[k] = value()
        ws()
        if line:sub(pos, pos) == "," then pos = pos + 1 end
    end
    return r
end

---------------------------------------------------------------- the alphabet

local Alphabet = {}
Alphabet.__index = Alphabet
MC.Alphabet = Alphabet

function Alphabet.new(path, o)
    o = o or {}
    local self = setmetatable({ path = path, device = o.device or "this", primary = o.primary ~= false,
        online = o.online ~= false, chars = {}, next_pid = 0, next_temp = MC.U32 }, Alphabet)
    local f = path and io.open(path, "r")
    if f then
        for line in f:lines() do
            if line:find("%S") then
                local ok, r = pcall(MC.decodeRecord, line)
                if ok and r then self:_load(r) end
            end
        end
        f:close()
    end
    return self
end

function Alphabet:_load(r)
    if r.replaces then self.chars[r.replaces] = nil end
    if r.retired then self.chars[r.id] = nil return end
    r.glyph = MC.fromForm(r.form)
    if not r.glyph then return end
    self.chars[r.id] = r
    if r.id >= 0x80000000 then self.next_temp = math.min(self.next_temp, r.id - 1)
    else self.next_pid = math.max(self.next_pid, r.id + 1) end
end

function Alphabet:_append(rec)
    rec.addedAt = os.date("%Y-%m-%dT%H:%M:%S")
    rec.device = self.device
    if self.path then
        local f = io.open(self.path, "a")
        if f then f:write(MC.encodeRecord(rec), "\n") f:close() end
    end
    self:_load(rec)
    return self.chars[rec.id]
end

function Alphabet:_newId()
    if self.primary or self.online then return self.next_pid, false end
    return self.next_temp, true
end

function Alphabet:list()
    local t = {}
    for _, r in pairs(self.chars) do t[#t + 1] = r end
    table.sort(t, function(a, b) return a.id < b.id end)
    return t
end

function Alphabet:recognize(glyph)
    local best, best_d = nil, math.huge
    for _, r in ipairs(self:list()) do
        local d = MC.distance(glyph, r.glyph)
        if d < best_d then best, best_d = r, d end
    end
    if best and best_d <= best.tolerance then return best, best_d end
    return nil, best_d
end

--- The characters nearest to a drawing, the likeliest first: { { record =, distance =, likely = 0..1 }, ... }.
-- `likely` is a share: all characters together make 1. Each is measured with its own tolerance.
function Alphabet:rank(glyph, n)
    local all, sum = {}, 0
    for _, r in ipairs(self:list()) do
        local d = MC.distance(glyph, r.glyph)
        local weight = math.exp(-(d / r.tolerance) ^ 2)
        all[#all + 1] = { record = r, distance = d, likely = weight }
        sum = sum + weight
    end
    for _, e in ipairs(all) do e.likely = sum > 0 and e.likely / sum or 0 end
    table.sort(all, function(a, b)
        if a.likely ~= b.likely then return a.likely > b.likely end
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.record.id < b.record.id
    end)
    for i = #all, (n or 3) + 1, -1 do all[i] = nil end
    return all
end

function Alphabet:check(samples)
    if #samples < 3 then return nil, "draw it three times" end
    local gs = {}
    for i, s in ipairs(samples) do gs[i] = MC.normalize(s) end
    local mean = {}
    for i = 1, N do
        local sx, sy = 0, 0
        for _, g in ipairs(gs) do sx, sy = sx + g[i][1], sy + g[i][2] end
        mean[i] = { rnd(sx / #gs), rnd(sy / #gs) }
    end
    local spread = 0
    for _, g in ipairs(gs) do spread = math.max(spread, MC.distance(g, mean)) end
    if spread > MC.SPREAD_MAX then
        return nil, string.format("the drawings differ too much (%.2f): draw it the same way each time", spread)
    end
    local tol = math.min(MC.TOL_MAX, math.max(MC.TOL_MIN, spread * 2 + 0.04))
    for _, r in ipairs(self:list()) do
        if MC.distance(mean, r.glyph) < math.max(tol, r.tolerance) then
            return nil, string.format("too close to character %d (%s)", r.id, table.concat(r.meaning, " "))
        end
    end
    return mean, rnd(tol * 10000) / 10000
end

function Alphabet:enroll(samples, meaning)
    local glyph, tol = self:check(samples)
    if not glyph then return nil, tol end
    local pid, temp = self:_newId()
    if type(meaning) ~= "table" then meaning = { meaning } end
    return self:_append({ id = pid, form = MC.toForm(glyph), kind = "stroke", meaning = meaning,
        tolerance = tol, samples = #samples, temp = temp or nil })
end

function Alphabet:name(glyph, meaning)
    local hit = self:recognize(glyph)
    if hit then return hit end
    local pid, temp = self:_newId()
    return self:_append({ id = pid, form = MC.toForm(glyph), kind = "stroke", meaning = meaning or {},
        tolerance = MC.TOL_MIN, samples = 0, temp = temp or nil })
end

--- Sends a character to the end of the line of history: retired, never reused, kept in the file.
function Alphabet:retire(id)
    if not self.chars[id] then return false end
    self:_append({ id = id, form = self.chars[id].form, kind = "stroke", meaning = self.chars[id].meaning,
        tolerance = self.chars[id].tolerance, samples = 0, retired = true })
    return true
end

--- Another meaning for the same shape: a new record under the same number, the old line stays in the file.
function Alphabet:redefine(id, meaning)
    local r = self.chars[id]
    if not r then return nil end
    return self:_append({ id = id, form = r.form, kind = "stroke", meaning = type(meaning) == "table" and meaning or { meaning },
        tolerance = r.tolerance, samples = r.samples })
end

function Alphabet:item(id)
    local r = self.chars[id]
    return { id = id, glyph = r.glyph, meaning = r.meaning, expr = tostring(id) }
end

function Alphabet:snap(glyph, meaning, expr)
    local hit = self:recognize(glyph)
    if hit then return { id = hit.id, glyph = hit.glyph, meaning = hit.meaning, expr = expr } end
    return { id = nil, glyph = glyph, meaning = meaning or {}, expr = expr }
end

function Alphabet:apply(op, a, b)
    local fn = MC[op]
    if not MC.OPS[op] then return nil, "no operation " .. tostring(op) end
    local glyph = MC.OPS[op] == 2 and fn(a.glyph, b.glyph) or fn(a.glyph)
    local meaning = {}
    if op == "join" then
        for _, x in ipairs(a.meaning) do meaning[#meaning + 1] = x end
        for _, x in ipairs(b.meaning) do meaning[#meaning + 1] = x end
    elseif op == "blend" then
        meaning = { "blend:" .. table.concat(a.meaning, " ") .. "|" .. table.concat(b.meaning, " ") }
    else
        meaning = { op .. ":" .. table.concat(a.meaning, " ") }
    end
    local expr = op .. "(" .. (a.expr or "?") .. (b and ("," .. (b.expr or "?")) or "") .. ")"
    return self:snap(glyph, meaning, expr)
end

function Alphabet:run(program)
    local stack = {}
    for _, p in ipairs(program) do
        local it = type(p) == "table" and p or self:item(p)
        local m = it.meaning
        local op = it.id ~= nil and #m == 1 and m[1]:match("^op:(%a+)$")
        if op and MC.OPS[op] then
            local arity = MC.OPS[op]
            if #stack < arity then return nil, op .. " needs " .. arity .. " characters before it" end
            local b = arity == 2 and table.remove(stack) or nil
            local a = table.remove(stack)
            stack[#stack + 1] = self:apply(op, a, b)
        else
            stack[#stack + 1] = it
        end
    end
    return stack
end

function Alphabet:actions(items)
    local out = {}
    for _, it in ipairs(items) do for _, x in ipairs(it.meaning) do out[#out + 1] = x end end
    return out
end

return MC
