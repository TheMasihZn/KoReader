-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Word vectors by meaning, read straight from the Gemma model file that is already on the phone.

    local Gemma = require("apps/kos/gemmavectors")
    local vectors, why = Gemma.open(path)    -- why: "nofile" | "notgguf" | "othermodel"
    vectors:word("کتاب")                      -- 51 numbers of length 1, near those of "book"; nil when unknown
    Gemma.find(q_root)                       -- vectors of the first model file on this device that fits, or nil, why

The model's first layer is a table with one row per word piece. A word is cut into pieces the way the model does it, the rows
are averaged, and 51 directions (gemmabasis.lua) are kept. Only the few rows needed are read, so the model does not
have to run: no gigabyte of memory, no waiting. The server's own embeddings of a single word are both slower
and worse at telling words by meaning, because the last layer is about the word that comes next.
Saved as a function, to write it in another language: functions/wordVectors.function. Change both together.
]]

local bit = require("bit")
local ffi = require("ffi")

local Gemma = {}
Gemma.__index = Gemma

local HEADER_MAX = 16 * 1024 * 1024 -- the part before the numbers; about 7 MB in Gemma 3
local Q8_0 = 8                      -- GGUF's number for 8-bit rows: blocks of a half float and 32 int8

---------------------------------------------------------------- the word pieces

-- Two independent 32-bit hashes of a string stand for it, so the 262,144 pieces need no Lua strings.
local function hash(p, from, len)
    local a, b = 5381, 0x1505
    for i = from, from + len - 1 do
        local c = p[i]
        a = bit.bxor(bit.tobit(a * 33), c)
        b = bit.tobit(bit.bxor(bit.rol(b, 7), c) + 0x3C6EF372)
    end
    return a, b
end

local SLOTS = 2 ^ 19
local function slot(a, b) return bit.band(bit.bxor(a, bit.rshift(a, 15), bit.lshift(b, 5)), SLOTS - 1) end

function Gemma:_id(text)
    local a, b = hash(ffi.cast("const uint8_t *", text), 0, #text)
    local s = slot(a, b)
    while self.ids[s] >= 0 do
        if self.h1[s] == a and self.h2[s] == b then return self.ids[s] end
        s = bit.band(s + 1, SLOTS - 1)
    end
end

--- The pieces of a word, as the model cuts it: neighbours are joined, the best known pair first (= the lowest number).
function Gemma:pieces(word)
    local parts = { "\226\150\129" } -- "▁", the model's space
    for ch in word:gmatch("[%z\1-\127\194-\244][\128-\191]*") do parts[#parts + 1] = ch end
    while true do
        local best, at
        for i = 1, #parts - 1 do
            local id = self:_id(parts[i] .. parts[i + 1])
            if id and (not best or id < best) then best, at = id, i end
        end
        if not at then break end
        parts[at] = parts[at] .. table.remove(parts, at + 1)
    end
    local out = {}
    for _, p in ipairs(parts) do out[#out + 1] = self:_id(p) end
    return out
end

---------------------------------------------------------------- the file

local function half(h) -- 16-bit float
    local e, m = bit.band(bit.rshift(h, 10), 31), bit.band(h, 1023)
    local v = e == 0 and m * 2 ^ -24 or (1 + m / 1024) * 2 ^ (e - 15)
    return h >= 32768 and -v or v
end

local SIZE = { [0] = 1, 1, 2, 2, 4, 4, 4, 1, nil, nil, 8, 8, 8 }

--- Reads the word pieces and the place of the word table. Returns true, or nil and why.
function Gemma:_header(dim, vocab)
    local head = self.file:read(HEADER_MAX)
    if not head or head:sub(1, 4) ~= "GGUF" then return nil, "notgguf" end
    local p, at, size = ffi.cast("const uint8_t *", head), 4, #head
    local function u32()
        if at + 4 > size then error("short") end
        at = at + 4
        return p[at - 4] + p[at - 3] * 256 + p[at - 2] * 65536 + p[at - 1] * 16777216
    end
    local function u64() local low = u32(); return low + u32() * 4294967296 end
    local function text()
        local n = u64()
        if at + n > size then error("short") end
        at = at + n
        return head:sub(at - n + 1, at)
    end
    local function skip(kind)
        if kind == 8 then local n = u64(); at = at + n
        elseif kind == 9 then
            local of, n = u32(), u64()
            if SIZE[of] then at = at + n * SIZE[of] else for _ = 1, n do skip(of) end end
        else at = at + (SIZE[kind] or error("kind")) end
    end

    u32() -- version
    local tensors, keys = u64(), u64()
    local align, found = 32, false
    for _ = 1, keys do
        local key, kind = text(), u32()
        if key == "tokenizer.ggml.tokens" then
            u32()
            if u64() ~= vocab then return nil, "othermodel" end
            for id = 0, vocab - 1 do
                local n = u64()
                if at + n > size then error("short") end
                local a, b = hash(p, at, n)
                local s = slot(a, b)
                while self.ids[s] >= 0 do s = bit.band(s + 1, SLOTS - 1) end
                self.ids[s], self.h1[s], self.h2[s] = id, a, b
                at = at + n
            end
            found = true
        elseif key == "general.alignment" and kind == 4 then align = u32()
        else skip(kind) end
    end
    local offset
    for _ = 1, tensors do
        local name, shape = text(), {}
        for i = 1, u32() do shape[i] = u64() end
        local kind, from = u32(), u64()
        if name == "token_embd.weight" then
            if kind ~= Q8_0 or shape[1] ~= dim or shape[2] ~= vocab then return nil, "othermodel" end
            offset = from
        end
    end
    if not (found and offset) then return nil, "othermodel" end
    self.table_at = math.ceil(at / align) * align + offset
    return true
end

---------------------------------------------------------------- vectors

local function fromBase64(text)
    local value = {}
    for i, c in ipairs({ ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"):byte(1, 64) }) do value[c] = i - 1 end
    local out, n = ffi.new("uint8_t[?]", #text), 0
    for i = 1, #text, 4 do
        local a, b, c, d = text:byte(i, i + 3)
        local x = value[a] * 262144 + value[b] * 4096 + (value[c] or 0) * 64 + (value[d] or 0)
        out[n], out[n + 1], out[n + 2] = bit.rshift(x, 16), bit.band(bit.rshift(x, 8), 255), bit.band(x, 255)
        n = n + 3
    end
    return out
end

local basis -- { dim, vocab, hello, row = double[53][1152] }
local function loadBasis()
    if basis then return basis end
    local B = require("apps/kos/gemmabasis")
    local bytes = fromBase64(B.rows)
    local n = #B.scale
    local q, row = ffi.cast("const int8_t *", bytes), ffi.new("double[?]", n * B.dim)
    for r = 0, n - 1 do
        for i = 0, B.dim - 1 do row[r * B.dim + i] = q[r * B.dim + i] * B.scale[r + 1] end
    end
    basis = { dim = B.dim, vocab = B.vocab, hello = B.hello, row = row, count = n - 2 }
    return basis
end

function Gemma:word(word)
    local ids = self:pieces(word)
    if #ids == 0 then return nil end
    local dim, row = basis.dim, basis.row
    local v, bytes = self.scratch, dim / 32 * 34
    ffi.fill(v, dim * 8)
    for _, id in ipairs(ids) do
        self.file:seek("set", self.table_at + id * bytes)
        local data = self.file:read(bytes)
        if not data or #data < bytes then return nil end
        local u, s = ffi.cast("const uint8_t *", data), ffi.cast("const int8_t *", data)
        for block = 0, dim / 32 - 1 do
            local at = block * 34
            local scale = half(u[at] + u[at + 1] * 256)
            for i = 0, 31 do v[block * 32 + i] = v[block * 32 + i] + s[at + 2 + i] * scale end
        end
    end
    local len = 0
    for i = 0, dim - 1 do len = len + v[i] * v[i] end
    if len == 0 then return nil end
    len = 1 / math.sqrt(len)
    -- Arabic, Persian and Urdu letters start with bytes D8 to DB
    local mean = (basis.count + (word:find("[\216-\219]") and 0 or 1)) * dim
    local out, total = {}, 0
    for r = 0, basis.count - 1 do
        local d = 0
        for i = 0, dim - 1 do d = d + row[r * dim + i] * (v[i] * len - row[mean + i]) end
        out[r + 1], total = d, total + d * d
    end
    if total == 0 then return nil end
    for r = 1, #out do out[r] = out[r] / math.sqrt(total) end
    return out
end

function Gemma.open(path)
    local file = io.open(path, "rb")
    if not file then return nil, "nofile" end
    local B = loadBasis()
    local self = setmetatable({ file = file, path = path, scratch = ffi.new("double[?]", B.dim),
        ids = ffi.new("int32_t[?]", SLOTS), h1 = ffi.new("int32_t[?]", SLOTS), h2 = ffi.new("int32_t[?]", SLOTS) }, Gemma)
    ffi.fill(self.ids, SLOTS * 4, 0xFF)
    local ok, good, why = pcall(self._header, self, B.dim, B.vocab)
    collectgarbage() -- the text of the header is no longer needed
    if ok and good then
        local hello, same = self:word("hello"), 0
        for i, x in ipairs(hello or {}) do same = same + x * B.hello[i] / 1000 end
        if same > 0.98 then return self end
        why = "othermodel"
    end
    file:close()
    return nil, ok and why or "notgguf"
end

function Gemma:close() self.file:close() end

--- The model files on this device: the one unpacked from the APK (ai/BundledFile.kt), then the user's own.
function Gemma.files(q_root)
    local lfs = require("libs/libkoreader-lfs")
    local folders, out = { q_root .. "/.q/models/llm" }, {}
    local ok, android = pcall(require, "android")
    if ok and type(android) == "table" and android.dir then
        table.insert(folders, 1, (android.dir:gsub("/files/?$", "")) .. "/no_backup/bundled-model")
    end
    for _, folder in ipairs(folders) do
        if lfs.attributes(folder, "mode") == "directory" then
            for name in lfs.dir(folder) do
                if name:match("%.gguf$") then out[#out + 1] = folder .. "/" .. name end
            end
        end
    end
    return out
end

function Gemma.find(q_root)
    local why = "nofile"
    for _, path in ipairs(Gemma.files(q_root)) do
        local vectors, reason = Gemma.open(path)
        if vectors then return vectors end
        why = reason
    end
    return nil, why
end

return Gemma
