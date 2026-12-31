-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- One set of icons for all devices (apps/kos/iconshare.lua): several devices, each with a folder, that meet at any time.
    luajit tools/corridor/iconshare_test.lua ]]
package.path = "frontend/?.lua;" .. package.path
local S = require("apps/kos/iconshare")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end

local function dev() return { here = {}, had = {}, journal = "" } end
--- What sync does, without files. sees: the journals this device can read now.
local function sync(d, sees)
    local texts = {} for by, o in pairs(sees) do texts[by] = o.journal end
    local shared = S.merge(texts)
    local tell, take = S.plan(d.here, d.had, shared)
    local taken = {} for _, o in pairs(shared) do taken[o.code] = true end
    for _, name in ipairs(tell) do
        local e = d.here[name] or { svg = "-", t = d.now, kind = "own" }
        local code = shared[name] and shared[name].code or S.claim(name, taken)
        taken[code] = true
        d.journal = d.journal .. S.line{ t = shared[name] and math.max(e.t, shared[name].t + 1) or e.t, name = name, svg = e.svg, code = code, kind = e.kind } .. "\n"
        if e.kind == "own" then d.had[name] = e.svg end
    end
    for _, name in ipairs(take) do
        local o = shared[name]
        d.here[name] = o.svg ~= "-" and { svg = o.svg, t = d.now, kind = "own" } or nil
        d.had[name] = o.svg
    end
    return #tell, #take
end

local a, b = dev(), dev()
local all = { a = a, b = b }
a.now, b.now = 100, 100
a.here["kos.app.files"] = { svg = "one", t = 90, kind = "own" }
sync(a, all) sync(b, all)
check(b.here["kos.app.files"].svg == "one", "the other device has it")
local t1, t2 = sync(a, all)
check(t1 == 0 and t2 == 0, "nothing to do a second time")
b.here["kos.app.files"], b.now, a.now = { svg = "two", t = 200, kind = "own" }, 201, 201
sync(b, all) sync(a, all)
check(a.here["kos.app.files"].svg == "two", "changed on the other one, changed here")
a.here["kos.app.files"], a.now = nil, 300
sync(a, all) sync(b, all)
check(b.here["kos.app.files"] == nil, "back to the standard icon, there too")
-- both change it before they meet: the newer one stays, on both
a.here["kos.app.q"], b.here["kos.app.q"] = { svg = "old", t = 400, kind = "own" }, { svg = "new", t = 410, kind = "own" }
sync(a, { a = a }) sync(b, { b = b }) sync(a, all) sync(b, all) sync(a, all)
check(a.here["kos.app.q"].svg == "new" and b.here["kos.app.q"].svg == "new", "the newer one: " .. a.here["kos.app.q"].svg .. " " .. b.here["kos.app.q"].svg)
-- an old file put in the place of a newer one on purpose
local m = S.merge{ a = a.journal, b = b.journal }
check(m["kos.app.files"].code == S.claim("kos.app.files", {}), "the address is made from the name")
-- two names with one address
local x, y
local by = {}
for i = 1, 100000 do
    local name, c = "kos.line.n" .. i, nil
    c = S.claim(name, {})
    if by[c] then x, y = by[c], name break end
    by[c] = name
end
local one = S.merge{ a = S.line{ t = 5, name = x, svg = "s", code = S.claim(x, {}), kind = "own" }, b = S.line{ t = 9, name = y, svg = "s", code = S.claim(y, {}), kind = "own" } }
check(one[x].code == S.claim(x, {}) and one[y].code == one[x].code + 1, "the older one keeps it, the other goes on")
check(S.claim(y, { [S.claim(x, {})] = true }) == one[x].code + 1, "known before: the next free one at once")
-- a program that only one device has
a.here["kos.app.mine"] = { svg = "prog", t = 1, kind = "program" }
sync(a, all) local _, took = sync(b, all)
check(took == 0 and not b.here["kos.app.mine"] and S.merge{ a = a.journal }["kos.app.mine"].kind == "program", "a program's icon is not put over the other's icons")
check(select(1, sync(a, all)) == 0, "and told once")
-- any order of meeting ends the same
math.randomseed(7)
for round = 1, 200 do
    local d = { a = dev(), b = dev(), c = dev() }
    local time = 1000
    for _ = 1, 30 do
        time = time + math.random(0, 3)
        local k = ({ "a", "b", "c" })[math.random(3)]
        local o = d[k]
        o.now = time
        local name = "kos.app.p" .. math.random(4)
        local what = math.random(4)
        if what == 1 then o.here[name] = { svg = "v" .. time .. k, t = time, kind = "own" }
        elseif what == 2 then o.here[name] = nil
        else
            local sees = { [k] = o }
            for other, z in pairs(d) do if math.random(2) == 1 then sees[other] = z end end
            sync(o, sees)
        end
    end
    for _ = 1, 4 do for _, k in ipairs{ "a", "b", "c" } do time = time + 1 d[k].now = time sync(d[k], d) end end
    local function state(o) local s = {} for name, e in pairs(o.here) do s[#s + 1] = name .. "=" .. e.svg end table.sort(s) return table.concat(s, " ") end
    check(state(d.a) == state(d.b) and state(d.b) == state(d.c), "round " .. round .. ": " .. state(d.a) .. " | " .. state(d.b) .. " | " .. state(d.c))
end
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
