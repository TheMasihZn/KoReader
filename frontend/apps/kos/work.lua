-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What UniOS is working on right now, in one place: the Task manager and every progress bar read it here (functions/taskState.function).

    local w = Work.start{ key = "docs", owner = "docs", title = "Documents", step = "Unpacking", state = "loading" }
    w:progress(done, total, step)   -- as often as one likes; total = nil: nobody knows how long it takes
    w:set("waiting", "for the microphone")
    w:finish()                      -- or w:fail(why), or w:cancel() when it was given up

    Work.list()        -- { { key, owner, title, step, state, done, total, part = 0 to 1 or nil, since, left = seconds or nil, stop, why }, … }
    Work.of(owner)     -- the same for one program, by its id; also before its window is there
    Work.watch(f)      -- f() when something changed, at most 5 times a second; returns a function that ends it
    Work.long(ms, what)   -- UniOS itself stood still that long, and what was in front

start takes also: stop = function (the user may end it), pid = its process, file = where another process writes "done<Tab>total<Tab>step",
read = function() return done, total, step end, for a calculation in a Lua state of its own. Without `state` a work that has a process
says by itself whether it calculates or waits. usual = name: what nobody can count (a program that starts) takes about as long as the last
one of that name, and part and left say so; such a guess stops at GUESS. The same key again takes the place of the old one.

States: waiting, loading, calculating, and two that nobody sets: stuck (it neither got further nor used the processor for STUCK seconds)
and failed (kept for KEEP seconds, so that it is seen). Programs of Android's side leave a file in Work.folder (Work.parse says how).

Nothing of the UI is needed to load this, and nothing runs while nobody looks.
]]

local Work = { STUCK = 20, KEEP = 600, EVERY = 0.2, GUESS = 0.95 }

local all = {} -- by key
local number = 0
local offset = 0 -- seconds that UniOS stood still: nobody could get further then

--- Replaceable for tests: seconds that only go forward, the used time of a process in ticks or nil, and what calls a function later.
Work._now = function()
    local ok, time = pcall(require, "ui/time")
    Work._now = ok and function() return time.to_s(time.now()) end or os.time
    return Work._now()
end
Work._ticks = function(pid)
    local f = io.open("/proc/" .. pid .. "/stat", "rb")
    local s = f and f:read("*a")
    if f then f:close() end
    local p = s and require("apps/kos/tasks").parse(s)
    return p and p.state ~= "Z" and p.ticks or nil
end
Work._later = function(seconds, f) require("ui/uimanager"):scheduleIn(seconds, f) end

-- How long a work of a name took the last time. Without UniOS's settings (another Lua state) nothing is kept.
function Work.usual(name)
    return G_reader_settings and (G_reader_settings:readSetting("work_usual") or {})[name]
end
function Work.store(name, seconds)
    if not G_reader_settings then return end
    local t = G_reader_settings:readSetting("work_usual") or {}
    t[name] = math.floor(seconds * 10 + 0.5) / 10
    G_reader_settings:saveSetting("work_usual", t)
end

local Entry = {}
Entry.__index = Entry

local nudge

function Work.start(o)
    number = number + 1
    local w = setmetatable(o or {}, Entry)
    w.key = w.key or (w.owner or "work") .. ":" .. number
    w.number, w.since = number, Work._now() - offset
    w.moved, w.began = w.since, Work._now()
    all[w.key] = w
    nudge()
    return w
end

-- Only stores: it is called in the innermost round of a calculation.
function Entry:progress(done, total, step)
    self.done, self.total = done, total
    if step then self.step = step end
end

function Entry:set(state, step)
    self.state, self.step = state, step or self.step
    self.moved = Work._now() - offset
    nudge()
end

function Entry:finish()
    if self.over then return end
    self.over = true
    if self.usual and Work.store then Work.store(self.usual, Work._now() - self.began) end
    if all[self.key] == self then all[self.key] = nil end
    nudge()
end

--- It was given up: how long it took says nothing.
function Entry:cancel()
    self.usual = nil
    self:finish()
end

function Entry:fail(why)
    if self.over then return end
    self.over, self.why, self.ended = true, why, Work._now() - offset
    nudge()
end

---------------------------------------------------------------- work of other processes

--- One line: title, state, step, done, total, pid, owner, with a tab between them. Empty = not known.
function Work.parse(line)
    local f = {}
    for v in ((line or ""):match("^[^\r\n]*") .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = v end
    if not f[1] or f[1] == "" or not f[2] then return nil end
    local function text(i) return f[i] ~= "" and f[i] or nil end
    return { title = f[1], state = text(2), step = text(3), done = tonumber(f[4]), total = tonumber(f[5]), pid = tonumber(f[6]), owner = text(7) }
end

local function read(path)
    local f = io.open(path, "rb")
    local s = f and f:read("*a")
    if f then f:close() end
    return s
end

--- Parts that know how far they are and are asked only when somebody looks: name -> function() return { work, … } end
Work.sources = {}

function Work.sources.files()
    local out = {}
    if not Work.folder then return out end
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(Work.folder, "mode") ~= "directory" then return out end
    for name in lfs.dir(Work.folder) do
        if name:match("%.work$") then
            local w = Work.parse(read(Work.folder .. "/" .. name))
            if w and w.pid and Work._ticks(w.pid) then
                w.key = "file:" .. name
                out[#out + 1] = w
            elseif w then os.remove(Work.folder .. "/" .. name) end -- its process is gone
        end
    end
    return out
end

function Work.sources.pieces()
    local Pieces, out = package.loaded["apps/kos/pieces"], {}
    for _, p in ipairs(Pieces and Pieces.rows() or {}) do
        if p.state == "run" or p.state == "wait" then
            out[#out + 1] = { key = "piece:" .. p.name, owner = "modules", title = p.title or p.name, state = p.state == "run" and "loading" or "waiting",
                done = p.have, total = p.size, stop = function() Pieces.pause(p) end }
        end
    end
    return out
end

function Work.sources.models()
    local Model, out = package.loaded["apps/kos/localmodel"], {}
    for key, m in pairs(Model and { model = Model, commands = Model.commands } or {}) do
        local ok, state, detail = pcall(m.state)
        if ok and (state == "unpacking" or state == "starting") then
            out[#out + 1] = { key = "start:" .. key, owner = "models", model = key, state = "loading", step = state, done = state == "unpacking" and tonumber(detail) or nil, total = state == "unpacking" and 100 or nil }
        end
    end
    return out
end

---------------------------------------------------------------- what the others see

-- Takes over what a source or a process says now, and remembers when it last got further.
local function look(w, now)
    if w.read then
        local ok, done, total, step = pcall(w.read)
        if ok and done then w.done, w.total, w.step = done, total, step or w.step end
    elseif w.file then
        local done, total, step = (read(w.file) or ""):match("^([%d.]+)\t([%d.]*)\t?([^\r\n]*)")
        if done then w.done, w.total, w.step = tonumber(done), tonumber(total), step ~= "" and step or w.step end
    end
    if w.done and not w.first then w.first, w.first_at = w.done, w.since end
    if w.done ~= w.last_done or w.step ~= w.last_step then w.last_done, w.last_step, w.moved = w.done, w.step, now end
    if w.pid then
        local ticks = Work._ticks(w.pid)
        w.working = ticks ~= nil and w.ticks ~= nil and ticks > w.ticks
        if ticks ~= w.ticks then w.ticks, w.moved = ticks, now end
    end
end

local function shown(w, now)
    local part = w.done and w.total and w.total > 0 and math.max(0, math.min(1, w.done / w.total)) or nil
    local state = w.ended and "failed" or w.state or (w.pid and not w.working and "waiting" or "calculating")
    -- without a process and without any progress so far nobody can tell
    if not w.ended and state ~= "waiting" and now - w.moved >= Work.STUCK and (w.pid or w.done) then state = "stuck" end
    local left
    if part and state ~= "waiting" and state ~= "stuck" and not w.ended and w.done > w.first and now - w.first_at >= 2 then
        left = (now - w.first_at) * (w.total - w.done) / (w.done - w.first)
    end
    local usual = not part and w.usual and not w.ended and Work.usual(w.usual)
    if usual and usual > 0 then part, left = math.min(Work.GUESS, (Work._now() - w.began) / usual), math.max(0, usual - (Work._now() - w.began)) end
    return { key = w.key, owner = w.owner, title = w.title or w.owner, step = w.step, state = state, done = w.done, total = w.total, part = part, model = w.model,
        since = Work._now() - w.began, left = left, stop = not w.ended and w.stop or nil, why = w.why, pid = w.pid, number = w.number }
end

local found = {} -- works of the sources, kept from look to look

local function current()
    local now, list, still = Work._now() - offset, {}, {}
    for key, w in pairs(all) do
        if w.ended and now - w.ended > Work.KEEP then all[key] = nil
        else
            if not w.ended then look(w, now) end
            list[#list + 1] = shown(w, now)
        end
    end
    for _, source in pairs(Work.sources) do
        local ok, works = pcall(source)
        for _, new in ipairs(ok and works or {}) do
            local w = found[new.key]
            if not w then
                number = number + 1
                w = { number = number, since = now, moved = now, began = Work._now() }
            end
            for _, k in ipairs{ "key", "owner", "title", "step", "state", "done", "total", "pid", "stop", "model" } do w[k] = new[k] end
            still[w.key] = w
            look(w, now)
            list[#list + 1] = shown(w, now)
        end
    end
    found = still
    return list
end

local ORDER = { stuck = 1, failed = 2, calculating = 3, loading = 3, waiting = 4 }

--- What needs the user first, then what works, then what waits; the newest last.
function Work.list()
    local list = current()
    table.sort(list, function(a, b)
        if ORDER[a.state] ~= ORDER[b.state] then return (ORDER[a.state] or 3) < (ORDER[b.state] or 3) end
        return a.number < b.number
    end)
    return list
end

function Work.of(owner)
    local out = {}
    for _, w in ipairs(Work.list()) do if w.owner == owner then out[#out + 1] = w end end
    return out
end

--- Takes a failed work off the list.
function Work.forget(key) if all[key] and all[key].ended then all[key] = nil nudge() end end

local watchers, ticking = {}, false

local function tick()
    ticking = false
    if not next(watchers) then return end
    local text, busy = {}, false
    for _, w in ipairs(Work.list()) do
        busy = busy or w.state ~= "failed"
        text[#text + 1] = table.concat({ w.key, w.state, tostring(w.step), w.part and math.floor(w.part * 1000) or tostring(w.done) }, "\t")
    end
    text = table.concat(text, "\n")
    if text ~= Work._seen then
        Work._seen = text
        for f in pairs(watchers) do pcall(f) end
    end
    if busy then nudge() end -- else the next start wakes it
end

function nudge()
    if ticking or not next(watchers) then return end
    ticking = true
    Work._later(Work.EVERY, tick)
end

function Work.watch(f)
    watchers[f] = true
    nudge()
    return function() watchers[f] = nil end
end

---------------------------------------------------------------- UniOS itself

--- It stood still for so long; called when that is over.
function Work.long(ms, what)
    offset = offset + ms / 1000 -- no work could move meanwhile, so none is stuck because of it
    Work.stood = { seconds = ms / 1000, what = what, at = os.time() }
end

return Work
