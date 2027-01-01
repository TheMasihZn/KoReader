-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Long calculations in a thread of their own, apart from the screen (functions/calcThread.function).

masih, 2027-01-01: "the UI thread has to be separated from the thread that does the computation, and a progress bar has to show when we can
start to work with the program."

    Calc.run{ module = "apps/kos/ui/manifold", name = "soft", args = { shapes, screen }, title = "Endless table", owner = "wall",
              done = function(result, why) … end }
    -- returns a job: job:cancel()

The module is loaded a second time in there, in a Lua that shares nothing with UniOS: it can calculate and read files, but knows no screen, no
settings and no window. Its function gets the args and, after the last one, progress(done, total, step), to be called as often as one likes.
Args and result are numbers, text, true, false and tables of them; they are copied. nil as result and why: it failed or was cancelled.

One calculation after the other. Each is a Work, so the Task manager and the bars show it. Where no thread can be started, or with the
setting kos_calc_apart = false, it runs at once in UniOS's own thread, with the same answer. Tested by tests/kos/calctest.lua.
]]

local Calc = { FIRST = 0.004, LAST = 0.05 } -- seconds between two looks whether it is done

local T, buffer -- the thread (apps/kos/qcore.lua: only the kernel's door calls C)
local queue, now = {}, nil -- jobs that wait, the one at work
local off -- why there is no thread

local function start()
    if T or off then return T ~= nil end
    local ok, why = pcall(function()
        buffer = require("string.buffer")
        T = assert(require("apps/kos/qcore").thread())
    end)
    if not ok then
        off = tostring(why)
        pcall(function() require("logger").warn("Calc: no thread of its own:", off) end)
    end
    return ok
end

local function apart()
    return not (rawget(_G, "G_reader_settings") and G_reader_settings:isFalse("kos_calc_apart")) and start()
end

local function later(seconds, f) return Calc.later(seconds, f) end
--- Replaceable for tests: calls f after some seconds.
function Calc.later(seconds, f) require("ui/uimanager"):scheduleIn(seconds, f) end

local function finish(job, result, why)
    if job.work then
        if job.cancelled then job.work:cancel() elseif why then job.work:fail(why) else job.work:finish() end
    end
    if job.done and not job.cancelled then job.done(result, why) end
end

local begin

local function look()
    local job = now
    local text = T:take()
    if not text then
        job.wait = math.min(Calc.LAST, job.wait * 1.3)
        return later(job.wait, look)
    end
    now = nil
    begin() -- the next one needn't wait for what is done with this answer
    local answer = buffer.decode(text)
    finish(job, answer.result, not answer.ok and (answer.why or "no answer") or nil)
end

begin = function()
    if now or not queue[1] then return end
    now = table.remove(queue, 1)
    local text = now.text
    now.text, now.wait = nil, Calc.FIRST
    if now.work then now.work:set("calculating") end
    T:give(text)
    later(now.wait, look)
end

local Job = {}
Job.__index = Job

--- Nobody wants the answer any more. done is not called. It ends at its next progress(), or is finished for nothing.
function Job:cancel()
    if self.over or self.cancelled then return end
    self.cancelled = true
    for i, job in ipairs(queue) do if job == self then table.remove(queue, i) return finish(self) end end
    if now == self then T:stop() end
end

function Calc.run(o)
    local args = o.args or {}
    local job = setmetatable({ done = function(...)
        if o.done then return o.done(...) end
    end }, Job)
    if not apart() then
        local ok, result = pcall(function()
            local list, n = { unpack(args, 1, o.count or #args) }, o.count or #args
            list[n + 1] = function() end
            return require(o.module)[o.name](unpack(list, 1, n + 1))
        end)
        job.over = true
        if o.done then o.done(ok and result or nil, not ok and tostring(result) or nil) end
        return job
    end
    if o.title then
        job.work = require("apps/kos/work").start{ key = o.key, owner = o.owner, title = o.title, state = "waiting", usual = o.usual,
            stop = function() job:cancel() end,
            read = function()
                if now == job then return T:how() end
            end }
    end
    job.text = buffer.encode({ module = o.module, name = o.name, args = args, count = o.count or #args })
    queue[#queue + 1] = job
    begin()
    return job
end

--- Is something calculating there, and why is there no thread, if there is none?
function Calc.state() return now ~= nil, off end

return Calc
