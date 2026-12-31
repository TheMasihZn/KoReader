-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- One active state: line format, plus and minus, order across devices, undo, snapshots, power cut (in-memory fs)
local S = dofile("frontend/apps/kos/qstate.lua")
local files = {}
local function newFs()
    local fs = {}
    function fs.read(p, o) return files[p] and files[p]:sub((o or 0) + 1) end
    function fs.append(p, s) files[p] = (files[p] or "") .. s end
    function fs.size(p) return files[p] and #files[p] end
    function fs.mkdir() end
    function fs.list(d)
        local out = {}
        for p in pairs(files) do if p:sub(1, #d + 1) == d .. "/" then out[#out + 1] = p:sub(#d + 2) end end
        table.sort(out); return out
    end
    return fs
end
local function same(a, b) return S.encode(a) == S.encode(b) end
local function open(dir, who) return S.open(newFs(), { dir = dir, instance = who, clock = function() return 1000 end }) end

-- JSON: round trip, Persian, escapes, damaged input, nothing is executed
for _, v in ipairs({ "سلام \"x\"\n\t\\ \1", 0, -1.5, 1e300, true, false, { "a", { b = { 1, 2 } } }, {} }) do
    assert(same(S.decode(S.encode(v)), v))
end
assert(S.decode('"\\u0633\\ud83d\\ude00"') == "س😀")
for _, bad in ipairs({ "", "{", '{"a":}', "[1,]", "[1 2]", '"x', "os.exit()", "1 2", '{"a":1}x', ("["):rep(5000) }) do
    assert(S.decode(bad) == nil, bad)
end
assert(not pcall(S.encode, print) and not pcall(S.encode, 0 / 0))

-- fixed sample: a reader in another language (Rust, Kotlin) must give the same bytes
local sample = '{"phi":8,"by":"fold","cmd":8,"op":"splice","path":"speech.words","at":3,"old":["cat"],"new":["dog"],"t":5,"kind":"replace","say":"no, dog"}'
assert(S.line(S.parseLine(sample)) == sample)
assert(not S.parseLine('{"phi":1,"by":"a","op":"run","path":"x"}'), "unknown kinds are not obeyed")
assert(not S.parseLine('{"phi":-1,"by":"a","op":"set","path":"x"}'))

-- commit, get, remove; a change that changes nothing is not written
local a = open("/d", "fold")
a:commit({ { op = "set", path = "panel.n.open", new = true }, { op = "set", path = "panel.n.mode", new = "+" } })
assert(a:get("panel.n.open") == true and a.phi == 2)
assert(#a:commit({ { op = "set", path = "panel.n.open", new = true } }) == 0)
a:commit({ { op = "splice", path = "w", new = { "I", "see", "a", "cat" } } })
local r = a:commit({ { op = "splice", path = "w", at = 3, remove = 1, new = { "dog" } } }, { say = "no, dog" })
assert(same(a:get("w"), { "I", "see", "a", "dog" }) and same(r[1].old, { "cat" }) and r[1].say == "no, dog")
assert(not pcall(a.commit, a, { { op = "set", path = "x", new = 1 } }, { phi = 3 }), "labels cannot replace fields")

-- minus: every earlier state comes back exactly
assert(same(a:at(3).w, { "I", "see", "a", "cat" }) and a:at(2).w == nil and same(a:at(0), {}))

-- undo, redo, undo of an older step, refusal
local before = files["/d/fold.jsonl"]
assert(a:undo()); assert(same(a:get("w"), { "I", "see", "a", "cat" }))
assert(files["/d/fold.jsonl"]:sub(1, #before) == before, "append-only")
local undo_id = a.hist[#a.hist].cmd .. "/fold"
assert(a:undo(undo_id)); assert(same(a:get("w"), { "I", "see", "a", "dog" }), "undo of the undo")
assert(a:undo("1/fold")); assert(a:get("panel.n.open") == nil and a:get("panel.n.mode") == nil, "a whole command")
assert(not a:undo("1/fold"), "not twice"); assert(not a:undo("77/fold"))
local ok, why = a:undo("3/fold"); assert(not ok and why:find("changed again"))

-- snapshot is a place, going back is a change
a:mark("0000")
a:commit({ { op = "set", path = "w" }, { op = "set", path = "z", new = { k = 1 } } })
assert(a:get("w") == nil)
a:restore(a:marks()[1]); assert(same(a:get("w"), { "I", "see", "a", "dog" }) and a:get("z") == nil)

-- two devices, any arrival order, the same state; each writes only its own file
local b = open("/d", "laptop")
assert(same(b.state, a.state))
local held = files["/d/laptop.jsonl"]; assert(held == nil)
b:commit({ { op = "set", path = "k", new = "from laptop" } })
local lap = files["/d/laptop.jsonl"]; files["/d/laptop.jsonl"] = nil           -- not arrived yet
a:commit({ { op = "set", path = "k", new = "from fold" } })
a:commit({ { op = "set", path = "k2", new = 1 } })
a:mark("0001")
files["/d/laptop.jsonl"] = lap
assert(#a:refresh() == 1, "the late change arrives"); b:refresh()
assert(same(a.state, b.state) and a:get("k") == "from laptop", "same phi: the instance name decides")
assert(a:atSeen(a:marks()[2].new).k == "from fold", "a snapshot does not move when late changes arrive")
local c = open("/d", "esp"); assert(same(c.state, a.state), "a new device rebuilds it")
assert(#a:refresh() == 0)

-- random: every order of arrival gives one state, and minus undoes plus all the way to empty
math.randomseed(7)
for _ = 1, 40 do
    local recs, people = {}, { "a", "b", "c" }
    for i = 1, 30 do
        local by = people[math.random(3)]
        local kind = math.random(10)
        local rec = { phi = i - math.random(0, 1), by = by .. i % 2, cmd = i }
        if kind == 1 then rec.op = "start"
        elseif kind < 6 then rec.op, rec.path, rec.at, rec.old, rec.new = "splice", "l", math.random(0, 4), { "x" }, { i, i }
        else rec.op, rec.path, rec.new = "set", "p" .. math.random(3), kind < 9 and i or nil end
        recs[i] = S.line(rec)
    end
    local want
    for _ = 1, 4 do
        for i = 30, 2, -1 do local j = math.random(i); recs[i], recs[j] = recs[j], recs[i] end
        local s = S.new()
        for _, l in ipairs(recs) do s:add(S.parseLine(l)) end
        want = want or S.encode(s.state)
        assert(S.encode(s.state) == want)
        assert(S.encode(s:at(#s.hist)) == want)
    end
end

-- power cut: a torn last line is skipped, a whole one without its newline is kept
files["/d/fold.jsonl"] = files["/d/fold.jsonl"] .. '{"phi":999,"by":"fo'
a = open("/d", "fold")
a:commit({ { op = "set", path = "after", new = 1 } })
assert(open("/d", "x"):get("after") == 1)
local nextphi = a.phi + 1
files["/d/fold.jsonl"] = files["/d/fold.jsonl"] .. S.line({ phi = nextphi, by = "fold", cmd = nextphi, op = "set", path = "whole", new = 2 })
a = open("/d", "fold")
a:commit({ { op = "set", path = "after", new = 3 } })
a = open("/d", "x"); assert(a:get("whole") == 2 and a:get("after") == 3 and a.damaged == 1)

-- the cases of the function qState
package.path = "tests/kos/?.lua;" .. package.path
local Cases = require("qstatecases")
print("qstate ok, " .. Cases.check(Cases.runLua, "lua") .. " cases of functions/qState.function")
