-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The program Cluster against a stand-in for the connections: devices, a program on all of them, what goes to and comes from others.
-- CLUSTERLIVE=1 UNIOS_CLUSTER=<home of a running unios-cluster.jar>: the real thing.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Cluster = require("apps/kos/cluster")
local Everywhere = require("apps/kos/everywhere")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local live = os.getenv("CLUSTERLIVE")
local App = require("apps/kos/appregistry").app("cluster")
local plugin = require("apps/filemanager/filemanager").instance.cluster
local function asked()
    local f = io.open(Cluster.folder() .. "/asked.jsonl")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
end

check(App and plugin and Cluster.watching, "the program is there and watches")
check(Cluster.there(), "the door is there")
local P = getmetatable(plugin).__index
check(P.show({ { "x", "y" }, { 1, 0.5 } }) == "x    y\n1    0.5" and P.show({ 1, 2 }) == "1\n2" and P.show(3.5) == "3.5", "answers as text")
local names = {}
for _, p in ipairs(P.programs()) do names[p.name] = p end
check(names.pi and names.curvature and names.ising, "the examples")

local got = {}
local steps = {
    function() plugin:launchApp() end,
    function()
        shot("devices")
        check(plugin.list and #plugin.list >= (live and 2 or 3), "the devices")
        plugin:run(live and names.curvature or names.pi)
    end,
    function() end,
    function()
        shot("result")
        Cluster.tunnel("b", "windows", function(port, secret) got.tunnel = tostring(port) .. (secret or "") end)
        Cluster.tunnel("c", "windows", function(port, _, why) got.refused = not port and why end)
        Cluster.map({ code = "x" }, function(answer, why, state) got.answer, got.why, got.state = answer, why, state end)
        Everywhere.arrived = function(name) got.arrived = name end
        if not live then io.open(Cluster.folder() .. "/arrived", "w"):close() end
        Everywhere.announce("dice-0123456789ab.zip")
        G_reader_settings:saveSetting("kos_truth_secret", { role = "truth" })
        package.loaded["apps/kos/hostserver"] = { PORT = 7304, running = function() return true end, key = function() return "KEY" end }
    end,
    function() end, function() end,
    function()
        if live then return end
        check(got.tunnel == "40123ABCD" and got.refused == "not near", "a tunnel, a refusal " .. tostring(got.tunnel) .. tostring(got.refused))
        check(got.answer and got.answer[2][2] == 0.5 and got.state.total == 100, "a job's answer")
        check(got.arrived == "dice-0123456789ab.zip", "a program that another device sent is installed")
        local a = asked()
        check(a:find('"/package", {"', 1, true) and a:find("dice-0123456789ab.zip", 1, true), "what is installed here goes to the others")
        check(a:find('"/truth", {"on": true}', 1, true), "the source of truth is told")
        check(a:find('"/offer", {', 1, true) and a:find('"secret": "KEY"', 1, true) and a:find('"port": 7304', 1, true), "the windows are offered")
        os.remove(Cluster.folder() .. "/door.json")
        Cluster.nodes(function(list, why) got.off = not list and why end)
    end,
    function()
        check(live or got.off == "off", "nothing there is said")
        if live then return end
        got.silent = require("socket").bind("127.0.0.1", 0) -- takes a connection and never answers
        local f = io.open(Cluster.folder() .. "/door.json", "w")
        f:write(('{"port": %d, "key": "K"}'):format(select(2, got.silent:getsockname())))
        f:close()
        Cluster.ask("GET", "/nodes", nil, function(_, why) got.late = why end, 1)
    end,
    function() check(live or got.late == "late", "a late answer is not called off " .. tostring(got.late)) end,
}
local function step(i)
    if not steps[i] then
        io.stderr:write(("%d checks, %d failed\n"):format(n, failed))
        return UIManager:quit(failed)
    end
    steps[i]()
    UIManager:scheduleIn(2, function() step(i + 1) end)
end
step(1)
