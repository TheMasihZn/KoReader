--[[--
The Rust kernel (kernel/qcore) must answer byte for byte like qstate.lua.
    cargo build --release --manifest-path kernel/qcore/Cargo.toml && luajit tests/kos/qcoretest.lua [cases] [seed]
Other builds: QCORE=<path of libqcore.so>.
]]
package.path = "tests/kos/?.lua;frontend/apps/kos/?.lua;" .. package.path
local ffi = require("ffi")
local QState = require("qstate")
local Cases = require("qstatecases")

local header = assert(io.open("kernel/qcore/qcore.h")):read("*a")
header = header:gsub("/%*.-%*/", ""):gsub('#ifdef __cplusplus.-#endif', ""):gsub("#[^\n]*", "")
ffi.cdef(header)
local lib = ffi.load(os.getenv("QCORE") or "./kernel/qcore/target/release/libqcore.so")

local function take(b)
    local text, ok = ffi.string(b.ptr, b.len), b.ok == 1
    lib.qcore_buf_free(b)
    return text, ok
end

local function runRust(steps)
    local s = lib.qcore_new()
    local answers, used = {}, ffi.new("size_t[1]")
    -- Lines to write: appended to the device's file by a real caller, then fed back.
    local function written(b)
        local text, ok = take(b)
        if not ok then return QState.encode({ error = text }) end
        assert(lib.qcore_feed(s, text, #text, used) >= 0 and used[0] == #text)
        return QState.encode(text)
    end
    local run = {
        feed = function(text)
            local fresh = tonumber(lib.qcore_feed(s, text, #text, used))
            return QState.encode({ fresh, tonumber(used[0]), tonumber(lib.qcore_damaged(s)) })
        end,
        commit = function(by, changes, labels, t)
            local c, l = QState.encode(changes), QState.encode(labels or {})
            return written(lib.qcore_commit(s, by, #by, c, #c, l, #l, t or -1))
        end,
        undo = function(by, id, labels, t)
            local l = QState.encode(labels or {})
            return written(lib.qcore_undo(s, by, #by, id, #id, l, #l, t or -1))
        end,
        restore = function(by, name, labels, t)
            local l = QState.encode(labels or {})
            return written(lib.qcore_restore(s, by, #by, name, #name, l, #l, t or -1))
        end,
        state = function(n) return (take(lib.qcore_state(s, n or -1))) end,
    }
    for i, st in ipairs(steps) do answers[i] = run[st[1]](st[2] or "", st[3] or "", st[4], st[5]) end
    lib.qcore_free(s)
    return "[" .. table.concat(answers, ",") .. "]"
end
-- `state` takes a number, so an absent one must stay nil.
local saved = Cases.check(function(steps)
    for _, s in ipairs(steps) do if s[1] == "state" and not s[2] then s[2] = -1 end end
    return runRust(steps)
end, "rust")

---------------------------------------------------------------- random cases: Lua and Rust side by side

local total, seed = tonumber(arg[1]) or 3000, tonumber(arg[2]) or os.time()
math.randomseed(seed)
local R = math.random
local function one(list) return list[R(#list)] end
local NAMES = { "fold", "laptop", "kindle-1", "a.b_c" }
local PATHS = { "a", "a.b", "a.b.c", "words", "list", "panel.notes.open", "سلام", "q\"\\" }
local WORDS = { "", "x", "سلام دنیا", "tab\there", "line\nbreak", "\1\31\127", "\\\"/", "\255\254 not utf-8", "😀" }

-- Below 1e11: from 1e14 on, a fraction can lie exactly between two 17-digit texts, and there LuaJIT rounds
-- up where C and Rust round to even. Both texts read back as the same number.
local function value(depth)
    local k = R(depth > 2 and 4 or 7)
    if k == 1 then return one(WORDS) end
    if k == 2 then return R(2) == 1 end
    if k == 3 then return R(-5, 2000) end
    if k == 4 then return one({ 0.1, -1.5e-7, 1 / 3, 1e300, 2 ^ 53, 2 ^ 53 - 1, -2 ^ 60, 5e-324, 123456.789, R(), R() * 10 ^ R(-30, 10), -0.0001 }) end
    local out = {}
    if k <= 6 then for i = 1, R(0, 4) do out[i] = value(depth + 1) end return out end
    for _ = 1, R(1, 4) do out[one(PATHS)] = value(depth + 1) end
    return out
end

local function items() local out = {} for i = 1, R(0, 4) do out[i] = value(1) end return out end

local function change(first)
    local k = R(12)
    if k <= 5 then return { op = "set", path = one(PATHS), new = R(5) > 1 and value(0) or nil } end
    if k <= 10 then
        return { op = "splice", path = one(PATHS), at = R(4) > 1 and R(-1, 6) or nil, remove = R(3) > 1 and R(0, 4) or nil,
            new = R(5) > 1 and items() or nil }
    end
    if k == 11 then return { op = "mark", path = one({ "0000", "one" }) } end
    if first or R(4) == 1 then return { op = "start" } end
    return { op = one({ "set", "nothing" }), path = one({ "", "a\n", "a" }), new = 1 }
end

-- A line of another device: usually right, sometimes with a field that is wrong, or cut and scribbled on.
local function foreign()
    local r = { phi = R(0, 40), by = one(NAMES), op = one({ "set", "set", "splice", "splice", "start", "mark" }) }
    if R(3) == 1 then r.cmd = R(0, 40) end
    if r.op ~= "start" then r.path = one(PATHS) end
    if r.op == "set" then r.old, r.new = R(2) == 1 and value(0) or nil, R(4) > 1 and value(0) or nil end
    if r.op == "splice" then r.at, r.old, r.new = R(0, 6), items(), items() end
    if r.op == "mark" then r.new = { [one(NAMES)] = R(0, 40), [one(NAMES)] = R(0, 40) } end
    if R(5) == 1 then r[one({ "say", "undoes", "z" })] = one({ "3/fold", "x", 5, true }) end
    local ok, line = pcall(QState.line, r)
    line = ok and line or "?"
    if R(8) == 1 then
        local bad = one({ "phi", "by", "op", "path", "at", "new", "cmd" })
        line = "{" .. QState.encode(bad) .. ":" .. one({ "-1", "1.5", '"x"', "null", "[]", "1e400", "01", "1.", "1e2", "9007199254740992", '"\\ud83d\\ude00"', '"\\ud83d"', "tru" })
            .. (line == "{}" and "}" or "," .. line:sub(2))
    end
    if R(10) == 1 then
        local at = R(#line)
        line = line:sub(1, at - 1) .. one({ "", '"', "{", "}", "\\", ",", "\0", " " }) .. line:sub(at + R(0, 2))
    end
    return line
end

local function steps()
    local out = {}
    for i = 1, R(2, 12) do
        local k, by, t = R(10), one(NAMES), R(2) == 1 and R(1, 2 ^ 31 - 1) * 900 or -1
        local labels = R(3) == 1 and { say = one(WORDS), [one({ "z", "b", "undoes" })] = one({ "1/fold", "2/laptop" }) } or {}
        if R(40) == 1 then labels.phi = 1 end
        if k <= 3 then
            local text = {}
            for j = 1, R(6) do text[j] = foreign() .. one({ "\n", "\n", "\n", "\r\n", "\n\n", " \11\n" }) end
            if R(4) == 1 then text[#text + 1] = foreign() end
            out[i] = { "feed", table.concat(text) }
        elseif k <= 6 then
            local c = {}
            for j = 1, R(0, 4) do c[j] = change(j == 1) end
            out[i] = { "commit", R(30) == 1 and one({ "a b", "" }) or by, c, labels, t }
        elseif k <= 8 then
            out[i] = { "undo", by, R(2) == 1 and "" or R(20) .. "/" .. one(NAMES), labels, t }
        elseif k == 9 then
            out[i] = { "restore", by, one({ "0000", "one" }), labels, t }
        else
            out[i] = { "state", R(-1, 12) }
        end
    end
    out[#out + 1] = { "state", -1 }
    return out
end

for i = 1, total do
    local s = steps()
    local a, b = Cases.runLua(s), runRust(s)
    if a ~= b then
        local parts = {}
        for j, st in ipairs(s) do parts[j] = QState.encode(st) end
        error(("seed %d, random case %d\n%s\nlua:  %s\nrust: %s"):format(seed, i, table.concat(parts, "\n"), a, b))
    end
end
print(("qcore: %d saved cases and %d random cases equal (seed %d)"):format(saved, total, seed))
