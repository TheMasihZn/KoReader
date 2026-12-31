-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The one executor of UniOS: everything that comes in and everything that goes out passes here as a single signal.

    Executor.input(from, what, value, when, fn)   a signal came in: "lockButton", "long", "500"; fn() is what it leads to
    Executor.run(what, fn, ...)            does it; an error stays here and is a signal too -> fn's results, or false and why
    Executor.output(from, what, labels)    something that took its time went out: "shell", "ls", { value = 0, allowed = true }
    Executor.failed(source, text)          an error somewhere else in the UI
    Executor.report()                      the chronicle as text, newest first

A signal is a delta event: the count of its kind goes up by one. Its entropy is what that event tells, in bits:

    ∂S = −log2 p,   p = (n + 1) / (N + K + 1)      n: this kind so far, N: all signals so far, K: kinds so far
                    p = 1 / (N + K + 1)            for a kind never seen before

so what always happens is worth almost nothing and what is new is worth much. The chronicle is the append-only log of
QState (apps/kos/qstate.lua, doc/qui.md): Q/.q/state/signals/<yyyy-mm>/<device>.jsonl, one line for each signal,

    {"phi":7,"by":"fold","cmd":7,"op":"set","path":"in.lockButton.long","old":3,"new":4,"t":…,"dS":2.1,"value":"500"}

`dS` is ∂S, `because` on an output is the phi of the input it came from. This is Shannon's entropy, which stands in for
masih's Framal Entropy until that has a definition that can be computed (as in apps/kos/entropycalc.lua).

What was said, typed or drawn is private and never written here, only that a command came out of it. Touches are not
written one by one. Android's side (lock button, errors, restarts) writes signals.tsv, also while UniOS is down;
drain() takes the lines over. Nothing runs on a timer.
]]

local Executor = {}

local unpack = unpack or table.unpack -- luacheck: ignore
local function pack(...) return { n = select("#", ...), ... } end
local log2 = function(x) return math.log(x) / math.log(2) end

---------------------------------------------------------------- pure

--- One part of a path: no dots, no control characters.
local function part(s) return (tostring(s):gsub("[%c%.%s]+", "_"):sub(1, 60)) end

--- What a signal of kind `path` tells now, in bits. store: a QState whose paths are the kinds.
function Executor.entropy(store, path)
    local total, kinds = 0, 0
    for _, n in pairs(store.state) do total, kinds = total + n, kinds + 1 end
    return log2((total + kinds + 1) / ((store.state[path] or 0) + 1))
end

--- Writes one signal. Returns its line and ∂S.
function Executor.write(store, side, from, what, labels)
    store:refresh()
    local path = side .. "." .. part(from) .. "." .. part(what)
    local dS = Executor.entropy(store, path)
    labels = labels or {}
    labels.dS = math.floor(dS * 1000 + 0.5) / 1000
    return store:commit({ { op = "set", path = path, new = (store:get(path) or 0) + 1 } }, labels)[1], dS
end

--- Lines of Android's file: { { t =, from =, what =, value = }, … }
function Executor.parse(text)
    local out = {}
    for line in (text or ""):gmatch("[^\n]+") do
        local t, from, what, value = line:match("^(%d+)\t([^\t]+)\t([^\t]+)\t([^\t]*)$")
        if t then out[#out + 1] = { t = tonumber(t), from = from, what = what, value = value } end
    end
    return out
end

--- Errors one after another: true when the UI has to start again. times: list, changed in place.
Executor.ERRORS, Executor.WITHIN = 5, 10
function Executor.tooMany(times, now)
    while times[1] and now - times[1] > Executor.WITHIN do table.remove(times, 1) end
    times[#times + 1] = now
    return #times >= Executor.ERRORS
end

---------------------------------------------------------------- on the device

local store, month, cause
local errors = {}

local function open()
    if store and month == os.date("%Y-%m") then return store end
    month = os.date("%Y-%m")
    local LiveState = require("apps/kos/livestate")
    store = require("apps/kos/qstate").open(LiveState.files(), {
        dir = LiveState.qRoot() .. "/.q/state/signals/" .. month, instance = LiveState.instance(),
        clock = function() return os.time() * 1000 end,
    })
    return store
end

--- The chronicle must never stop what it is about.
local function write(side, from, what, labels)
    local ok, rec = pcall(function() return (Executor.write(open(), side, from, what, labels)) end)
    if ok then return rec end
    store = nil
    require("logger").warn("Executor:", rec)
end

function Executor.input(from, what, value, when, fn)
    local rec = write("in", from, what, { value = value ~= "" and value or nil, when = when })
    if not fn then return rec end
    cause = rec and rec.phi
    local r = pack(pcall(fn))
    cause = nil
    if not r[1] then error(r[2], 0) end
    return unpack(r, 2, r.n)
end

function Executor.run(what, fn, ...)
    local because = cause
    cause = nil -- what fn runs itself has its own reason
    local r = pack(pcall(fn, ...))
    local ok = r[1] and r[2] ~= false
    write("out", what:match("^([^%.:]+)") or "run", what:match("^[^%.:]+[%.:](.+)$") or what,
        { because = because, failed = not ok and tostring(r[1] and r[3] or r[2]):sub(1, 200) or nil })
    if r[1] then return unpack(r, 2, r.n) end
    require("logger").warn("Executor:", what, r[2])
    return false, tostring(r[2])
end

--- For what isn't over when its function returns (a command in the terminal): one line, once it has ended.
function Executor.output(from, what, labels) return write("out", from, what, labels or {}) end

--- An error in the UI. Too many in a short time: it starts again. Returns true when it does.
function Executor.failed(source, text)
    write("in", "error", source, { value = tostring(text):match("[^\n]*"):sub(1, 200) })
    if not Executor.tooMany(errors, os.time()) then return false end
    errors = {}
    require("ui/uimanager"):restartKOReader("errors one after another: " .. source)
    return true
end

--- What Android's signals change here.
local TAKES = {
    ["touch.longPress"] = function(s)
        local ms = tonumber(s.value)
        if not ms or ms < 200 or ms > 5000 or G_reader_settings:isTrue("kos_hold_chosen") then return end
        G_reader_settings:saveSetting("ges_hold_interval_ms", ms)
        require("device/gesturedetector").ges_hold_interval = require("ui/time").ms(ms)
    end,
    ["system.error"] = function()
        local _ = require("gettext")
        require("ui/uimanager"):show(require("ui/widget/notification"):new{
            text = _("UniOS ended with an error and started again. The Error inbox has it."), timeout = 6,
        })
    end,
}

--- Takes over what Android's side wrote. Called when UniOS starts and when it comes to the front.
function Executor.drain(file)
    if not file then
        local ok, android = pcall(require, "android")
        if not (ok and type(android) == "table" and android.dir) then return 0 end
        file = android.dir .. "/signals.tsv"
    end
    local taken, count = file .. ".taken", 0
    for _i = 1, 2 do -- first what was left over when UniOS ended here the last time
        local f = io.open(taken, "rb")
        if f then
            local text = f:read("*a")
            f:close()
            os.remove(taken)
            for _j, s in ipairs(Executor.parse(text)) do
                Executor.input(s.from, s.what, s.value, s.t)
                local take = TAKES[s.from .. "." .. s.what]
                if take then pcall(take, s) end
                count = count + 1
            end
        end
        if not os.rename(file, taken) then break end
    end
    return count
end

--- The lock button was held: UniOS's assistant.
function Executor.assistant()
    Executor.run("assistant.open", function()
        local UIManager = require("ui/uimanager")
        UIManager:broadcastEvent(require("ui/event"):new("AlmWindow"))
    end)
end

function Executor.report()
    local s = open()
    s:refresh()
    local out, sum = {}, 0
    for i = #s.hist, 1, -1 do
        local r = s.hist[i]
        sum = sum + (tonumber(r.dS) or 0)
        if #out < 200 then
            out[#out + 1] = ("%s  %s  ∂S = %.2f bit%s%s"):format(os.date("%m-%d %H:%M:%S", math.floor((r.when or r.t or 0) / 1000)),
                r.path or r.op, tonumber(r.dS) or 0, r.value and "  " .. tostring(r.value) or "", r.failed and "  ✗ " .. tostring(r.failed) or "")
        end
    end
    return ("%d signals this month, S = %.1f bit\n\n"):format(#s.hist, sum) .. table.concat(out, "\n")
end

return Executor
