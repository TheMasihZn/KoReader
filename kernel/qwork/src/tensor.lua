-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tensors for simulations, in plain Lua so that a job can also loop over them itself: the numbers are t[1] … t[t.size], the last index
-- runs fastest, and t.shape is the list of sizes. Every operation makes a new tensor.
--   tensor.new({3, 3}, 0)  tensor.new({3, 3}, function(i, j) return … end)  tensor.of({{1, 2}, {3, 4}})  tensor.eye(4)
--   t:get(i, j)  t:set(value, i, j)  t:map(f)  t:totable()  a + b, a - b, a * 2, a * b (by element), a / 2, -a
--   tensor.einsum("ij,jk->ik", a, b)     any contraction, trace, transposition or outer product, up to any number of tensors
--   tensor.solve(a, b)  tensor.inverse(a)  tensor.det(a)      square matrices; b is a vector or a matrix
local T, mt = {}, {}
mt.__index = mt
local floor, abs, concat = math.floor, math.abs, table.concat

local function is(t) return type(t) == "table" and getmetatable(t) == mt end
T.is = is

local function strides(shape)
    local s, n = {}, 1
    for i = #shape, 1, -1 do s[i] = n; n = n * shape[i] end
    return s, n
end

local function make(shape)
    local own = {}
    for i, n in ipairs(shape) do
        if type(n) ~= "number" or n < 1 or n ~= floor(n) then error("tensor: a size must be a whole number above 0", 0) end
        own[i] = n
    end
    local s, n = strides(own)
    return setmetatable({ shape = own, stride = s, size = n }, mt), n
end

function T.new(shape, value)
    local t, n = make(shape)
    if type(value) == "function" then
        local at, d = {}, #t.shape
        for i = 1, d do at[i] = 1 end
        for k = 1, n do
            t[k] = value(unpack(at, 1, d))
            for i = d, 1, -1 do
                at[i] = at[i] + 1
                if at[i] <= t.shape[i] then break end
                at[i] = 1
            end
        end
    else
        value = value or 0
        for k = 1, n do t[k] = value end
    end
    return t
end

--- From nested lists, from { shape = …, data = … } (how a tensor travels), or a tensor itself.
function T.of(v)
    if is(v) then return v end
    if type(v) == "number" then return T.new({}, v) end
    if v.shape and v.data then
        local t, n = make(v.shape)
        if #v.data ~= n then error("tensor: the numbers do not fit the shape", 0) end
        for k = 1, n do t[k] = v.data[k] end
        return t
    end
    local shape, at = {}, v
    while type(at) == "table" do shape[#shape + 1] = #at; at = at[1] end
    local t = make(shape)
    local k = 0
    local function fill(x, d)
        if d > #shape then
            if type(x) ~= "number" then error("tensor: only numbers", 0) end
            k = k + 1; t[k] = x
            return
        end
        if type(x) ~= "table" or #x ~= shape[d] then error("tensor: the lists have different lengths", 0) end
        for i = 1, shape[d] do fill(x[i], d + 1) end
    end
    fill(v, 1)
    return t
end

function T.eye(n) return T.new({ n, n }, function(i, j) return i == j and 1 or 0 end) end

local function place(t, ...)
    local k = 1
    if select("#", ...) ~= #t.shape then error("tensor: it has " .. #t.shape .. " indices", 0) end
    for d = 1, #t.shape do
        local i = select(d, ...)
        if type(i) ~= "number" or i < 1 or i > t.shape[d] or i ~= floor(i) then error("tensor: index " .. d .. " is outside", 0) end
        k = k + (i - 1) * t.stride[d]
    end
    return k
end
function mt:get(...) return self[place(self, ...)] end
function mt:set(value, ...) self[place(self, ...)] = value; return self end

function mt:map(f)
    local out, n = make(self.shape)
    for k = 1, n do out[k] = f(self[k]) end
    return out
end

function mt:totable()
    local k = 0
    local function level(d)
        if d > #self.shape then k = k + 1; return self[k] end
        local out = {}
        for i = 1, self.shape[d] do out[i] = level(d + 1) end
        return out
    end
    return level(1)
end

local function each(a, b, f)
    if type(a) == "number" then return b:map(function(y) return f(a, y) end) end
    if type(b) == "number" then return a:map(function(x) return f(x, b) end) end
    if not (is(a) and is(b)) or concat(a.shape, ",") ~= concat(b.shape, ",") then error("tensor: the shapes differ", 0) end
    local out, n = make(a.shape)
    for k = 1, n do out[k] = f(a[k], b[k]) end
    return out
end
function mt.__add(a, b) return each(a, b, function(x, y) return x + y end) end
function mt.__sub(a, b) return each(a, b, function(x, y) return x - y end) end
function mt.__mul(a, b) return each(a, b, function(x, y) return x * y end) end
function mt.__div(a, b) return each(a, b, function(x, y) return x / y end) end
function mt.__unm(a) return a:map(function(x) return -x end) end

--- Two tensors: the letters that both have and the result does not are summed in the innermost loop.
local function pair(ia, a, ib, b, out)
    local size, order, seen = {}, {}, {}
    local function sizes(names, t)
        for d = 1, #names do
            local c = names:sub(d, d)
            if size[c] and size[c] ~= t.shape[d] then error("einsum: the index " .. c .. " has two sizes", 0) end
            size[c] = t.shape[d]
        end
    end
    sizes(ia, a) sizes(ib, b)
    local function add(names) for c in names:gmatch(".") do if not seen[c] then seen[c] = true; order[#order + 1] = c end end end
    add(out)
    local free = #order
    add(ia) add(ib)
    local shape = {}
    for d = 1, free do shape[d] = size[order[d]] or error("einsum: the index " .. order[d] .. " is only in the result", 0) end
    local r = T.new(shape, 0)
    local function steps(names, t)
        local s = {}
        for i, c in ipairs(order) do
            s[i] = 0
            for d = 1, #names do if names:sub(d, d) == c then s[i] = s[i] + t.stride[d] end end -- twice the same letter: the diagonal
        end
        return s
    end
    local sa, sb, sr, n = steps(ia, a), steps(ib, b), r.stride, #order
    if n == 0 then r[1] = a[1] * b[1] return r end
    local da, db, dr, last = sa[n], sb[n], n <= free and sr[n] or 0, size[order[n]]
    local function loop(d, ka, kb, kr)
        if d == n then
            if dr == 0 then
                local s = 0
                for i = 0, last - 1 do s = s + a[ka + i * da] * b[kb + i * db] end
                r[kr] = r[kr] + s
            else
                for i = 0, last - 1 do local k = kr + i * dr; r[k] = r[k] + a[ka + i * da] * b[kb + i * db] end
            end
            return
        end
        local x, y, z = sa[d], sb[d], d <= free and sr[d] or 0
        for i = 0, size[order[d]] - 1 do loop(d + 1, ka + i * x, kb + i * y, kr + i * z) end
    end
    loop(1, 1, 1, 1)
    return r
end

function T.einsum(how, ...)
    local left, out = how:gsub("%s", ""):match("^([%a,]*)%->(%a*)$")
    if not left then error('einsum: written like "ij,jk->ik"', 0) end
    local names, given = {}, { ... }
    for n in (left .. ","):gmatch("(%a*),") do names[#names + 1] = n end
    if #names ~= #given then error("einsum: " .. #names .. " tensors are named, " .. #given .. " given", 0) end
    for i, t in ipairs(given) do
        given[i] = T.of(t)
        if #names[i] ~= #given[i].shape then error("einsum: tensor " .. i .. " has " .. #given[i].shape .. " indices", 0) end
    end
    for i = 1, #out do if out:find(out:sub(i, i), i + 1, true) then error("einsum: an index is twice in the result", 0) end end
    local one = T.new({}, 1)
    if #given == 1 then return pair(names[1], given[1], "", one, out) end
    local n, t = names[1], given[1]
    for i = 2, #given do
        local keep = out
        if i < #given then -- everything that is still needed later
            local later, seen = out .. concat(names, "", i + 1), {}
            keep = ""
            for c in (n .. names[i]):gmatch(".") do if not seen[c] and later:find(c, 1, true) then seen[c] = true; keep = keep .. c end end
        end
        t = pair(n, t, names[i], given[i], keep)
        n = keep
    end
    return t
end

--- Gauss with the largest pivot. Returns the solution rows and the determinant.
local function gauss(a, b, m)
    a = T.of(a)
    local n = a.shape[1]
    if #a.shape ~= 2 or n ~= a.shape[2] then error("tensor: not a square matrix", 0) end
    local r, det = {}, 1
    for i = 1, n do
        r[i] = {}
        for j = 1, n do r[i][j] = a[(i - 1) * n + j] end
        for j = 1, m do r[i][n + j] = b[(i - 1) * m + j] end
    end
    for c = 1, n do
        local p = c
        for i = c + 1, n do if abs(r[i][c]) > abs(r[p][c]) then p = i end end
        if r[p][c] == 0 then return nil, 0 end
        if p ~= c then r[p], r[c] = r[c], r[p]; det = -det end
        local top = r[c]
        det = det * top[c]
        for i = 1, n do
            if i ~= c then
                local row = r[i]
                local f = row[c] / top[c]
                if f ~= 0 then for j = c, n + m do row[j] = row[j] - f * top[j] end end
            end
        end
    end
    for i = 1, n do for j = n + 1, n + m do r[i][j] = r[i][j] / r[i][i] end end
    return r, det
end

function T.solve(a, b)
    b = T.of(b)
    local n, m = T.of(a).shape[1], b.shape[2] or 1
    if #b.shape > 2 or b.shape[1] ~= n then error("tensor: the right side does not fit", 0) end
    local r = gauss(a, b, m) or error("tensor: the matrix has no inverse", 0)
    local out = make(b.shape)
    for i = 1, n do for j = 1, m do out[(i - 1) * m + j] = r[i][n + j] end end
    return out
end
function T.inverse(a) return T.solve(a, T.eye(T.of(a).shape[1])) end
function T.det(a) local _, d = gauss(a, {}, 0) return d end

return T
