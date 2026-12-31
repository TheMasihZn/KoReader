-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/gemmavectors_test.lua [model.gguf]   (run from the koreader root, with LuaJIT)
-- Without a model file: a small made-up GGUF checks the reader's refusals. With Gemma 3 1B: the vectors themselves and
-- the examples of functions/wordVectors.function (add --print to print the answers, for new examples).
package.path = "frontend/?.lua;" .. package.path
local Gemma = require("apps/kos/gemmavectors")
local checks, failures = 0, 0
local function check(name, cond, got)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name .. (got and ("  got: " .. tostring(got)) or "")) end
end

local path = os.tmpname()
local function refused(bytes)
    local f = io.open(path, "wb"); f:write(bytes); f:close()
    local v, why = Gemma.open(path)
    return v == nil and why
end
local function u32(n) return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, 0) end
local function u64(n) return u32(n) .. "\0\0\0\0" end
local function str(s) return u64(#s) .. s end
check("no file", select(2, Gemma.open("/nowhere/x.gguf")) == "nofile")
check("not a model", refused("hello") == "notgguf")
check("cut off", refused("GGUF" .. u32(3) .. u64(1)) == "notgguf")
check("another model", refused("GGUF" .. u32(3) .. u64(1) .. u64(2) .. str("a.b") .. u32(8) .. str("text")
    .. str("tokenizer.ggml.tokens") .. u32(9) .. u32(8) .. u64(1) .. str("x")
    .. str("token_embd.weight") .. u32(2) .. u64(32) .. u64(1) .. u32(8) .. u64(0)) == "othermodel")
os.remove(path)

if arg[1] then
    local g = assert(Gemma.open(arg[1]))
    local JSON = require("apps/kos/qstate")
    local function thousandths(v)
        for i, x in ipairs(v or {}) do v[i] = math.floor(x * 1000 + 0.5) end
        return v or {}
    end
    local steps = {
        pieces = function(w) return g:pieces(w) end,
        vector = function(w) return thousandths(g:word(w)) end,
        near = function(a, b)
            local x, y, d = g:word(a), g:word(b), 0
            for i = 1, #x do d = d + x[i] * y[i] end
            return thousandths({ d })[1]
        end,
    }
    local base = "functions/wordVectors.function/wordVectors."
    local want = arg[2] ~= "--print" and assert(io.open(base .. "output")):lines()
    for line in assert(io.open(base .. "input")):lines() do
        local out = {}
        for i, step in ipairs(assert(JSON.decode(line))) do out[i] = steps[step[1]](unpack(step, 2)) end
        local got = JSON.encode(out)
        if want then check("example " .. line, got == want(), got) else print(got) end
    end
    if not want then os.exit(0) end
    local function near(a, b)
        local x, y, d = g:word(a), g:word(b), 0
        for i = 1, #x do d = d + x[i] * y[i] end
        return d
    end
    check("51 numbers", #g:word("hello") == 51)
    check("length 1", math.abs(near("سلام", "سلام") - 1) < 1e-9)
    check("one piece", #g:pieces("hello") == 1)
    for _, t in ipairs({ { "book", "کتاب", "bread" }, { "king", "queen", "phone" }, { "water", "آب", "سرباز" }, { "red", "قرمز", "دکتر" } }) do
        check(table.concat(t, " "), near(t[1], t[2]) > near(t[1], t[3]) + 0.15, near(t[1], t[2]) .. " " .. near(t[1], t[3]))
    end
end
print(string.format("gemmavectors: %d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
