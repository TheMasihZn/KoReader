-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The one executor: signals, their entropy, errors, what Android's side wrote (in memory, with stand-ins for the device)
package.path = "frontend/?.lua;" .. package.path
local files = {}
local fs = {
    read = function(p, o) return files[p] and files[p]:sub((o or 0) + 1) end,
    append = function(p, s) files[p] = (files[p] or "") .. s end,
    size = function(p) return files[p] and #files[p] end,
    mkdir = function() end,
    list = function(d)
        local o = {}
        for p in pairs(files) do if p:sub(1, #d + 1) == d .. "/" then o[#o + 1] = p:sub(#d + 2) end end
        table.sort(o) return o
    end,
}
local did, settings, detector = {}, {}, {}
package.preload["logger"] = function() return { warn = function() end } end
package.preload["gettext"] = function() return function(s) return s end end
package.preload["apps/kos/livestate"] = function()
    return { qRoot = function() return "/Q" end, files = function() return fs end, instance = function() return "fold" end }
end
package.preload["ui/uimanager"] = function()
    return { restartKOReader = function(_, why) did[#did + 1] = "restart " .. why end, show = function() did[#did + 1] = "show" end,
        broadcastEvent = function(_, e) did[#did + 1] = e end }
end
package.preload["ui/event"] = function() return { new = function(_, name) return name end } end
package.preload["ui/widget/notification"] = function() return { new = function(_, o) return o end } end
package.preload["device/gesturedetector"] = function() return detector end
package.preload["ui/time"] = function() return { ms = function(n) return n * 1000 end } end
G_reader_settings = { saveSetting = function(_, k, v) settings[k] = v end } -- luacheck: ignore

local E, S = require("apps/kos/executor"), require("apps/kos/qstate")
local function near(a, b) return math.abs(a - b) < 1e-9 end
local function log(b) return math.log(b) / math.log(2) end

-- entropy: the first signal of all tells nothing (it is the only thing that can happen), a new kind much, a habit little
local s = S.open(fs, { dir = "/s", instance = "a" })
local _, d = E.write(s, "in", "key", "a")
assert(near(d, 0))
_, d = E.write(s, "in", "key", "a"); assert(near(d, log(3 / 2)), "n=1, N=1, K=1")
_, d = E.write(s, "in", "key", "b"); assert(near(d, log(4)), "new, N=2, K=1")
for _i = 1, 50 do _, d = E.write(s, "in", "key", "a") end
assert(d < 0.2, "a habit")
assert(s:get("in.key.a") == 52 and s:get("in.key.b") == 1)
-- all kinds and "something new" together are certain
local p = 2 ^ -E.entropy(s, "in.key.new")
for path in pairs(s.state) do p = p + 2 ^ -E.entropy(s, path) end
assert(near(p, 1))
-- the chronicle is an ordinary QState: read again it is the same, one step back undoes a signal
local again = S.open(fs, { dir = "/s", instance = "a" })
assert(again:get("in.key.a") == 52 and again.damaged == 0)
assert(s:at(#s.hist - 1)["in.key.a"] == 51)
local rec = E.write(s, "out", "a.b c", "d\n.e")
assert(rec.path == "out.a_b_c.d_e", rec.path)

-- running
local function last(n) local h = S.open(fs, { dir = "/Q/.q/state/signals/" .. os.date("%Y-%m"), instance = "fold" }).hist return h[#h - (n or 0)] end
assert(E.run("app.notes", function(a, b) return a, nil, b end, 1, 2) == 1)
assert(select("#", E.run("app.notes", function() return 1, nil, 3 end)) == 3 and last().path == "out.app.notes" and not last().failed)
local ok, why = E.run("app.x", function() error("boom") end)
assert(ok == false and why:find("boom") and last().failed:find("boom"), "an error stays an answer")
ok, why = E.run("app.x", function() return false, "not here" end)
assert(ok == false and why == "not here" and last().failed == "not here")
assert(E.input("camera", "blink", nil, nil, function() return E.run("event:Home", function() return "yes" end) end) == "yes")
assert(last().path == "out.event.Home" and last().because == last(1).phi and last(1).path == "in.camera.blink")
E.run("event:Home", function() end); assert(last().because == nil and not last().failed)
assert(not pcall(E.input, "camera", "blink", nil, nil, function() error("x") end))
E.run("event:Home", function() end); assert(last().because == nil, "the reason goes with its error")

-- errors: five within ten seconds start the UI again, slow ones don't
local t = {}
for i = 1, 4 do assert(not E.tooMany(t, i)) end
assert(E.tooMany(t, 5))
t = {}
for i = 1, 20 do assert(not E.tooMany(t, i * 3)) end
for i = 1, 5 do assert(E.failed("event:onTap", "no\nstack") == (i == 5)) end
assert(#did == 1 and did[1] == "restart errors one after another: event:onTap" and last().value == "no")
assert(not E.failed("event:onTap", "no"), "counting starts again")

-- Android's side
did = {}
local name = os.tmpname()
local function write(path, text) local f = io.open(path, "wb") f:write(text) f:close() end
write(name .. ".taken", "1766246400000\tlockButton\tlong\t510\n") -- UniOS ended while it read this
write(name, "1766246401000\ttouch\tlongPress\t1600\n1766246402000\tsystem\terror\tboom\ndamaged\n1766246403000\ttouch\tlongPress\t9\n")
assert(E.drain(name) == 4)
assert(settings.ges_hold_interval_ms == 1600 and detector.ges_hold_interval == 1600000, "9 ms is refused")
assert(#did == 1 and did[1] == "show")
assert(last(3).path == "in.lockButton.long" and last(3).value == "510" and last(3).when == 1766246400000)
assert(E.drain(name) == 0 and not io.open(name) and not io.open(name .. ".taken"))

did = {}
E.assistant(); assert(did[1] == "AlmWindow" and last().path == "out.assistant.open")
assert(E.report():find("in%.lockButton%.long"))

-- the examples of functions/executor.function
local answers = io.lines("functions/executor.function/executor.output")
for q in io.lines("functions/executor.function/executor.input") do
    local kind, rest = q:match("^(%S+) (.+)$")
    local got
    if kind == "signals" then
        local store, r, dS = S.open(fs, { dir = "/ex" .. q, instance = "a" })
        for side, from, what in rest:gmatch("(%w+)%.(%w+)%.(%w+)") do r, dS = E.write(store, side, from, what) end
        got = ("%d to %d, %.3f"):format(r.old or 0, r.new, dS)
    else
        local times, many = {}
        for at in rest:gmatch("%d+") do many = E.tooMany(times, tonumber(at)) end
        got = many and "restart" or "go on"
    end
    local want = answers()
    assert(got == want, q .. ": " .. got .. ", not " .. tostring(want))
end

-- a full or missing disk stops nothing
fs.append = function() error("no space") end
assert(E.run("app.notes", function() return "still" end) == "still")
print("executor ok")
