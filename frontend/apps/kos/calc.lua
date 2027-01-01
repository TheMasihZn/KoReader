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

local SHARED = [[
typedef struct {
    uint64_t lock[16], bell[16];
    int32_t state, cancel; /* 0 nothing, 1 to do, 2 at work, 3 done */
    size_t n, m;
    char *in, *out;
    double done, total;
    char step[160];
} UniosCalc;
int uniosLock(void *) __asm__("pthread_mutex_lock");
int uniosUnlock(void *) __asm__("pthread_mutex_unlock");
int uniosRing(void *) __asm__("pthread_cond_signal");
void *uniosKeep(size_t, size_t) __asm__("calloc");
void uniosDrop(void *) __asm__("free");
]]

-- What runs in the other Lua. Gets the address of the struct in two halves and where modules lie; gives back the address of the thread's function.
local THREAD = [=[
local ffi = require("ffi")
ffi.cdef[[
]=] .. SHARED .. [=[
int uniosWait(void *, void *) __asm__("pthread_cond_wait");
]]
local C, buffer = ffi.C, require("string.buffer")
return function(text)
    local high, low, path = text:match("^(%d+) (%d+) (.*)$")
    local S = ffi.cast("UniosCalc *", ffi.cast("uintptr_t", ffi.cast("uint64_t", tonumber(high)) * 4294967296ULL + tonumber(low)))
    package.path = path
    local function progress(done, total, step)
        if S.cancel == 1 then error("cancelled", 0) end
        S.done, S.total = done or -1, total or -1
        if step then step = tostring(step):sub(1, 158) ffi.copy(S.step, step, #step + 1) end
    end
    local function work(job)
        local f = require(job.module)[job.name]
        job.args[job.count + 1] = progress
        return f(unpack(job.args, 1, job.count + 1))
    end
    local function thread()
        C.uniosLock(S.lock)
        while true do
            while S.state ~= 1 do C.uniosWait(S.bell, S.lock) end
            S.state = 2
            C.uniosUnlock(S.lock)
            local ok, result = pcall(function() return work(buffer.decode(ffi.string(S["in"], S.n))) end)
            local good, out = pcall(buffer.encode, { ok = ok, result = ok and result or nil, why = not ok and tostring(result) or nil })
            if not good then out = buffer.encode({ ok = false, why = out }) end
            C.uniosLock(S.lock)
            S.out = C.uniosKeep(#out + 1, 1)
            ffi.copy(S.out, out, #out)
            S.m, S.state = #out, 3
        end
    end
    jit.off(thread)
    UNIOS_THREAD = ffi.cast("void *(*)(void *)", thread) -- kept: a global of this Lua
    return ("%.0f"):format(tonumber(ffi.cast("uintptr_t", UNIOS_THREAD)))
end
]=]

local ffi, C, S, buffer
local queue, now = {}, nil -- jobs that wait, the one at work
local off -- why there is no thread

local function start()
    if S or off then return S ~= nil end
    local ok, why = pcall(function()
        ffi = require("ffi")
        buffer = require("string.buffer")
        ffi.cdef(SHARED .. [[ int uniosCalcThread(uint64_t *, void *, void *, void *) __asm__("pthread_create"); ]])
        C = ffi.C
        local other = assert(require("apps/kos/qcore").inner(function() return "" end))
        assert(other:load("return (function() " .. THREAD .. " end)()(...)", "calc"))
        local s = ffi.cast("UniosCalc *", C.uniosKeep(1, ffi.sizeof("UniosCalc"))) -- zeros are an open lock; never given back
        assert(s ~= nil, "no memory")
        local v = ffi.cast("uint64_t", ffi.cast("uintptr_t", s))
        local fine, at = other:call(nil, ("%.0f %.0f %s"):format(tonumber(v / 4294967296ULL), tonumber(v % 4294967296ULL), package.path))
        assert(fine and tonumber(at), at)
        Calc.other, Calc.thread = other, ffi.new("uint64_t[1]")
        assert(C.uniosCalcThread(Calc.thread, nil, ffi.cast("void *", ffi.cast("uintptr_t", tonumber(at))), nil) == 0, "no thread")
        S = s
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
    C.uniosLock(S.lock)
    local ready = S.state == 3
    local text
    if ready then
        text = ffi.string(S.out, S.m)
        C.uniosDrop(S.out) C.uniosDrop(S["in"])
        S.out, S["in"], S.state = nil, nil, 0
    end
    C.uniosUnlock(S.lock)
    if not ready then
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
    C.uniosLock(S.lock)
    S["in"] = C.uniosKeep(#text + 1, 1)
    ffi.copy(S["in"], text, #text)
    S.n, S.cancel, S.done, S.total, S.step[0], S.state = #text, 0, -1, -1, 0, 1
    C.uniosRing(S.bell)
    C.uniosUnlock(S.lock)
    later(now.wait, look)
end

local Job = {}
Job.__index = Job

--- Nobody wants the answer any more. done is not called. It ends at its next progress(), or is finished for nothing.
function Job:cancel()
    if self.over or self.cancelled then return end
    self.cancelled = true
    for i, job in ipairs(queue) do if job == self then table.remove(queue, i) return finish(self) end end
    if now == self then S.cancel = 1 end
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
                if now ~= job or S.done < 0 then return end
                local step = ffi.string(S.step)
                return S.done, S.total >= 0 and S.total or nil, step ~= "" and step or nil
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
