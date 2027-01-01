-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The cluster: all devices of one person that are paired under Devices, as one computer (functions/cluster.function). The Android app
and the program on a computer keep the connections; this talks to the one on this device, over 127.0.0.1 with a key that only UniOS
can read (cluster/Door.kt of the Android repository says what it answers). Nothing here waits: every answer comes to a function.

    Cluster.there()                       does the part that keeps the connections run?
    Cluster.nodes(function(list, why) end)
    Cluster.map(o, done, progress)        o = { code =, inputs =, shared =, limit =, needs =, only =, title = }; done(answer, why, state)
                                          → a job with :stop(). A program that names its own inputs needs only code.
    Cluster.tunnel(device, service, function(port, secret, why) end)       a program of that device, here
    Cluster.watch()                       once at the start: offers the windows, sends what is installed, tells who the source of truth is

`code` runs on other devices too, in a closed process: no files, no network, no other programs (kernel/qwork).
]]
local JSON = require("json")
local UIManager = require("ui/uimanager")
local socket = require("socket")

local Cluster = { EVERY = 3 }

local function lfs() return require("libs/libkoreader-lfs") end

function Cluster.folder()
    if Cluster._folder then return Cluster._folder end
    local ok, android = pcall(require, "android")
    if ok and type(android) == "table" and android.dir then Cluster._folder = android.dir:gsub("/+$", "") .. "/cluster"
    else Cluster._folder = os.getenv("UNIOS_CLUSTER") or (os.getenv("HOME") or "") .. "/.unios-cluster" end
    return Cluster._folder
end

local function door()
    local f = io.open(Cluster.folder() .. "/door.json", "rb")
    if not f then return end
    local s = f:read("*a")
    f:close()
    local ok, t = pcall(JSON.decode, s)
    if ok and type(t) == "table" and t.port and t.key then return t end
end
function Cluster.there() return door() ~= nil end

---------------------------------------------------------------- questions that nobody waits for

local open, ticking = {}, false -- coroutines with a connection

local function tick()
    for i = #open, 1, -1 do
        local ok, more = coroutine.resume(open[i])
        if not ok then require("logger").warn("cluster:", more) end
        if not ok or coroutine.status(open[i]) == "dead" then table.remove(open, i) end
    end
    ticking = #open > 0
    if ticking then UIManager:scheduleIn(0.05, tick) end
end

local function exchange(d, method, path, body, patience)
    local c = socket.tcp()
    c:settimeout(0)
    local till = socket.gettime() + patience
    local function wait() coroutine.yield() return socket.gettime() < till end
    local ok, why = c:connect("127.0.0.1", d.port)
    while not ok and why ~= "already connected" do
        if why ~= "timeout" and why ~= "Operation already in progress" or not wait() then c:close() return nil, "off" end
        ok, why = c:connect("127.0.0.1", d.port)
    end
    local out = ("%s %s HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Key: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s"):format(method, path, d.key, #body, body)
    local at = 1
    while at <= #out do
        local sent, err, part = c:send(out, at)
        at = (sent or part or at - 1) + 1
        if not sent and (err ~= "timeout" or not wait()) then c:close() return nil, err == "timeout" and "late" or "off" end
    end
    local parts = {}
    while true do
        local all, err, part = c:receive(65536)
        parts[#parts + 1] = all or part
        if err == "closed" then break end
        if err and (err ~= "timeout" or not wait()) then c:close() return nil, err == "timeout" and "late" or "off" end
    end
    c:close()
    local head, text = table.concat(parts):match("^(.-)\r\n\r\n(.*)$")
    local code = head and head:match("^HTTP/%S+ (%d+)")
    if code ~= "200" then return nil, text and text ~= "" and text or "off" end
    local fine, t = pcall(JSON.decode, text)
    if not fine then return nil, "off" end
    return t
end

--- done(answer) or done(nil, why); why is "off" when nothing keeps the connections on this device, "late" when there was no answer in time.
function Cluster.ask(method, path, body, done, patience)
    done = done or function() end
    local d = door()
    if not d then return UIManager:nextTick(done, nil, "off") end
    open[#open + 1] = coroutine.create(function()
        local answer, why = exchange(d, method, path, body and JSON.encode(body) or "", patience or 60)
        done(answer, why)
    end)
    if not ticking then ticking = true UIManager:nextTick(tick) end
end

---------------------------------------------------------------- what programs use

function Cluster.nodes(done) Cluster.ask("GET", "/nodes", nil, done) end

function Cluster.map(o, done, progress)
    local job = {}
    local shown = require("apps/kos/work").start{ owner = "cluster", title = o.title, step = require("gettext")("On all devices"), stop = function() job:stop() done(nil, "stopped") end }
    local tell = done
    done = function(...) shown:finish() return tell(...) end
    local function look()
        if job.stopped then return end
        Cluster.ask("GET", "/job?id=" .. job.id, nil, function(state, why)
            if job.stopped then return end
            if not state then return done(nil, why) end
            if state.done then return done(state.answer or state.results, state.error, state) end
            shown:progress(state.finished, state.total)
            if progress then progress(state) end
            UIManager:scheduleIn(0.5, look)
        end)
    end
    function job:stop()
        self.stopped = true
        shown:finish()
        if self.id then Cluster.ask("POST", "/cancel?id=" .. self.id) end
    end
    Cluster.ask("POST", "/map", o, function(t, why)
        if not t then return not job.stopped and done(nil, why) end
        job.id = t.job
        if job.stopped then return job:stop() end
        look()
    end)
    return job
end

function Cluster.tunnel(device, service, done)
    Cluster.ask("POST", "/tunnel", { to = device, service = service }, function(t, why) done(t and t.port, t and t.secret, why) end)
end

---------------------------------------------------------------- what this device gives and gets by itself

local function role()
    local t = G_reader_settings:readSetting("kos_truth_secret") -- program Truth keeps it
    return type(t) == "table" and t.role == "truth"
end

local told = {}
local function look()
    local stamp = lfs().attributes(Cluster.folder() .. "/door.json", "modification")
    if not stamp then told = {} return end
    if told.stamp ~= stamp then told = { stamp = stamp } end -- started anew: it knows nothing any more
    local Host = package.loaded["apps/kos/hostserver"]
    local key = Host and Host.running() and Host.key() or ""
    if told.key ~= key and (told.key or key ~= "") then
        Cluster.ask("POST", "/offer", { service = "windows", port = key ~= "" and Host.PORT or 0, secret = key })
    end
    told.key = key
    local truth = role()
    if told.truth ~= truth then Cluster.ask("POST", "/truth", { on = truth }) end
    told.truth = truth
    if lfs().attributes(Cluster.folder() .. "/arrived", "mode") then
        Cluster.ask("GET", "/arrived", nil, function(list)
            for _, p in ipairs(list or {}) do require("apps/kos/everywhere").arrived(p.name, p.sha256) end
        end)
    end
end

function Cluster.watch()
    if Cluster.watching then return end
    Cluster.watching = true
    require("apps/kos/everywhere").announce = function(name) Cluster.ask("POST", "/package", { file = name, kind = "program" }) end
    UIManager:whenAwake(Cluster.EVERY, look) -- no clock of its own: nothing is asked while nothing happens
end

return Cluster
