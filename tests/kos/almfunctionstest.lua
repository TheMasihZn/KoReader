-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Runs the examples of functions/{almAnswer,almGlance,almChronicle,newFiles}.function on the code.
-- From the repository root: luajit tests/kos/almfunctionstest.lua   (--print shows the answers of the code)
package.path = "frontend/?.lua;" .. package.path
local JsonPretty = require("apps/kos/jsonpretty")
local AlmAnswers = require("apps/kos/almanswers")
local Chronicle = require("apps/kos/chronicle")
local AlmGlance = require("apps/kos/almglance")
local PRINT = arg[1] == "--print"

---------------------------------------------------------------- JSON with null
local NULL = {}
local function lua(n)
    if n.kind == "null" then return NULL end
    if n.kind == "array" then local o = {}; for i, v in ipairs(n.items) do o[i] = lua(v) end; return o end
    if n.kind == "object" then local o = {}; for _, e in ipairs(n.entries) do o[e.key] = lua(e.value) end; return o end
    if n.kind == "number" then return tonumber(n.value) end
    return n.value
end
local function text(v)
    if v == NULL or v == nil then return "null" end
    if type(v) == "number" then return string.format("%d", v) end
    if type(v) == "table" then
        local o = {}
        for i = 1, v.n or #v do o[i] = text(v[i]) end
        return "[" .. table.concat(o, ", ") .. "]"
    end
    return (Chronicle.encode({ note = v }):match('^{"note":(.*)}$'))
end

---------------------------------------------------------------- the ALM plugin, without its windows
local function stub(name, value) package.loaded[name] = value end
stub("gettext", function(s) return s end)
stub("ffi/util", { template = function(t, ...)
    local a = { ... }
    return (t:gsub("%%(%d)", function(n) return tostring(a[tonumber(n)]) end))
end })
stub("dispatcher", { registerAction = function() end })
local widget = { new = function(_s, o) return o end }
stub("ui/widget/infomessage", widget); stub("ui/widget/inputdialog", widget); stub("ui/widget/textviewer", widget)
stub("ui/uimanager", { show = function() end, close = function() end, forceRePaint = function() end, nextTick = function(_s, f) f() end })
stub("ui/widget/container/widgetcontainer", { extend = function(_s, o) o.__index = o; return o end })
stub("logger", { warn = function() end }); stub("json", {})
local case
stub("apps/kos/services", { enabled = function() return case.llm end })
require("apps/kos/localmodel")._device = { status = function() return case.status end, start = function() end, stop = function() end }
local Alm = dofile("plugins/alm.koplugin/main.lua")
local function reply(c)
    case = c
    local by, why
    local alm = setmetatable({
        isLocal = function() return c["local"] end,
        request = function(_s, _q, _f, _told, done) if c.error then done(nil, c.error) else done("text") end; return { stop = function() end } end,
        record = function(_s, e) by, why = e.by, e.why; return e end,
        showAnswer = function() return { tell = function() end, close = function() end } end, showOldAnswer = function() end,
    }, Alm)
    alm:ask(c.question, c.files)
    return { by, why, n = 2 }
end

---------------------------------------------------------------- the steps
local answers = assert(AlmAnswers.load("plugins/alm.koplugin/source.csv"))
local function write(path, s) local f = assert(io.open(path, "wb")); f:write(s); f:close() end
local steps = {
    draw = function(r) return answers:draw(function() return r end).index end,
    at = function(n) local a = answers:at(n); return a and { a.index, a.value, a.verse, a.verdict, a.advice } end,
    step = function(n, by) local a = answers:step(n, by); return a and a.index end,
    reply = reply,
    seconds = function(chars) return string.format("%.2f", AlmGlance.seconds(chars)) end,
    place = function(a, dp)
        local x, y, w, h = AlmGlance.place({ x = a[1], y = a[2], w = a[3], h = a[4] }, dp)
        return { x, y, w, h }
    end,
    path = Chronicle.path,
    encode = Chronicle.encode,
    heard = function(chronicle, store, now)
        local q = os.tmpname(); os.remove(q); os.execute("mkdir -p " .. q .. "/voice")
        write(q .. "/c", chronicle); write(q .. "/voice/transcript.jsonl", store)
        local h = Chronicle.heard(q, q .. "/c", now)
        os.execute("rm -r " .. q)
        return h and { h.text, h.from, h.to }
    end,
}
local function newFiles(c)
    local function at(path)
        local node = c.tree
        for name in path:sub(3):gmatch("[^/]+") do node = node[name] end
        return node
    end
    local lfs = {
        dir = function(path)
            local names = { ".", ".." }
            for name in pairs(at(path)) do names[#names + 1] = name end
            table.sort(names)
            local i = 0
            return function() i = i + 1; return names[i] end
        end,
        attributes = function(path)
            local node = at(path)
            if type(node) == "table" then return { mode = "directory" } end
            return { mode = "file", modification = node }
        end,
    }
    local out = {}
    for i, f in ipairs(Chronicle.newFiles("/Q", c.since, lfs, c.limit)) do out[i] = f.path:sub(4) end
    return out
end

local bad, count = 0, 0
for _, name in ipairs({ "almAnswer", "almGlance", "almChronicle", "newFiles" }) do
    local base = "functions/" .. name .. ".function/" .. name
    local want = io.open(base .. ".output", "rb")
    for line in io.lines(base .. ".input") do
        local c = lua(assert(JsonPretty.parse(line)))
        local got = name == "newFiles" and newFiles(c) or steps[c[1]] and steps[c[1]](unpack(c, 2))
        got = text(got)
        local expected = want and want:read("*l")
        count = count + 1
        if PRINT then
            print(got)
        elseif got ~= expected then
            bad = bad + 1
            print("FAIL " .. name .. "\n  " .. line .. "\n  want " .. tostring(expected) .. "\n  got  " .. got)
        end
    end
    if want then want:close() end
    if PRINT then print("---") end
end
if not PRINT then print(string.format("almfunctions: %d cases, %d failed", count, bad)) end
os.exit(bad == 0 and 0 or 1)
