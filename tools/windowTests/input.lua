-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Touches and Android's messages are read even while a timer is always due again (a slow painting under an animation).
dofile(DIR .. "/pre.lua")
local UIManager, Input, time = require("ui/uimanager"), require("device").input, require("ui/time")
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local sleep = require("ffi/util").usleep

local reads, waits, longest, last = 0, 0, 0, nil
local real = Input.waitEvent
Input.waitEvent = function(self, now, deadline, ...)
    if last then longest = math.max(longest, time.to_ms(time.now() - last)) end
    reads = reads + 1
    local before = time.now()
    local events = real(self, now, deadline, ...)
    if time.now() - before > time.ms(20) then waits = waits + 1 end
    last = time.now()
    return events
end

local ends, ticks = time.now() + time.s(2), 0
local function tick()
    ticks = ticks + 1
    if time.now() < ends then
        UIManager:scheduleIn(0.016, tick)
        sleep(30000) -- the painting that follows takes 30 ms: the timer is due again when it is done
        return
    end
    local failed = 0
    local function check(ok, what) if not ok then failed = failed + 1 log("FAIL", what) end end
    check(reads >= 8, "input is read while the timer is always due: " .. reads .. " times in 2 s")
    check(longest < 400, "never long without input: " .. math.floor(longest) .. " ms")
    check(ticks > 30, "the timer goes on: " .. ticks)
    check(waits <= 2, "it does not wait while tasks are due: " .. waits)
    Input.waitEvent = real
    log("4 checks, " .. failed .. " failed")
    UIManager:quit(0)
end
reads, last = 0, time.now()
UIManager:nextTick(tick)
