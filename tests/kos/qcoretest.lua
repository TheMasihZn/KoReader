-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The Rust kernel (kernel/qcore) must answer byte for byte like qstate.lua.
    cargo build --release --manifest-path kernel/qcore/Cargo.toml && luajit tests/kos/qcoretest.lua [cases] [seed]
Other builds: QCORE=<path of libqcore.so>.
]]
package.path = "tests/kos/?.lua;frontend/?.lua;" .. package.path
local QCore = require("apps/kos/qcore")
local QState = require("apps/kos/qstate")
local Cases = require("qstatecases")

local library = os.getenv("QCORE") or "./kernel/qcore/target/release/libqcore.so"
assert(QCore.load(library))

-- the declarations are the ones of the header
local function words(s) return (s:gsub("/%*.-%*/", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end
local header = assert(io.open("kernel/qcore/qcore.h")):read("*a")
header = header:gsub("#ifdef __cplusplus.-#endif", ""):gsub("#[^\n]*", "")
assert(words(header) == words(QCore.CDEF), "apps/kos/qcore.lua and qcore.h declare different functions")

local function runRust(steps)
    local core, answers = QCore.new(), {}
    for i, s in ipairs(steps) do
        if s[1] == "state" then
            answers[i] = core:state(s[2]) -- already JSON
        elseif s[1] == "feed" then
            answers[i] = QState.encode({ core:feed(s[2]) })
        else
            local text, why = core[s[1]](core, s[2], s[3], s[4], s[5])
            answers[i] = QState.encode(text or { error = why })
        end
    end
    core:free()
    return "[" .. table.concat(answers, ",") .. "]"
end

local saved = Cases.check(runRust, "rust")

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
-- the command "QUI kernel": the same comparison on a device's own log, without writing to it
local files = { ["/s/laptop.jsonl"] = '{"phi":3,"by":"laptop","op":"set","path":"a","new":1}\nbroken\n{"phi":9' }
local fs = {
    read = function(p, o) return files[p] and files[p]:sub((o or 0) + 1) end,
    append = function(p, s) files[p] = (files[p] or "") .. s end,
    size = function(p) return files[p] and #files[p] end,
    mkdir = function() end,
    list = function()
        local out = {}
        for p in pairs(files) do out[#out + 1] = p:match("[^/]+$") end
        table.sort(out)
        return out
    end,
}
local qui = require("apps/kos/qui").new{ store = QState.open(fs, { dir = "/s", instance = "fold" }) }
qui.kernel = library
local function agrees(changes)
    local before = QState.encode(files)
    local report = assert(qui:run("QUI kernel"))
    assert(report:find((": %d changes, 1 damaged"):format(changes), 1, true), report)
    assert(QState.encode(files) == before, "the check writes nothing")
end
agrees(1)
assert(qui:script("panel new notes panel Notes\npanel open notes\ndelta notes + one\nback\nsnapshot"))
agrees(#qui.store.hist)
files["/s/fold.jsonl"] = files["/s/fold.jsonl"] .. '{"phi":50,"by"'
assert(qui:run("QUI kernel"))
local real = QCore.commit
QCore.commit = function(...) local t, why = real(...) return t and t:gsub("one", "ONE"), why end
local ok, why = qui:run("QUI kernel")
assert(not ok and why:find("differs in commit"), "a difference is reported")
QCore.commit = real

print(("qcore: %d saved cases and %d random cases equal (seed %d)"):format(saved, total, seed))
