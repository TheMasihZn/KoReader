-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Calculations in a thread of their own (apps/kos/calc.lua). KO_RUN=<koreader> <koreader>/luajit tests/kos/calctest.lua
package.path = "frontend/?.lua;tests/kos/calc/?.lua;" .. package.path
local ffi = require("ffi")
ffi.cdef[[ int usleep(unsigned); typedef struct { long s, n; } CalcTime; int clock_gettime(int, CalcTime *); ]]
local t = ffi.new("CalcTime")
local function seconds() ffi.C.clock_gettime(1, t) return tonumber(t.s) + tonumber(t.n) / 1e9 end
local tasks = {}
package.loaded["ui/uimanager"] = { scheduleIn = function(_, s, f) tasks[#tasks + 1] = { seconds() + s, f } end, unschedule = function() end }
local Calc, Work = require("apps/kos/calc"), require("apps/kos/work")
Work._now = seconds
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL", what) end end
local longest, rounds = 0, 0
local function turn(max, stop) -- the loop of the screen; longest: the longest time it stood still
    local till = seconds() + max
    while seconds() < till and not stop() do
        local a = seconds()
        for i = #tasks, 1, -1 do if tasks[i][1] <= a then table.remove(tasks, i)[2]() end end
        longest, rounds = math.max(longest, seconds() - a), rounds + 1
        ffi.C.usleep(500)
    end
end
local Sums = require("sums")
local a = seconds()
local own = Sums.roots(3e6, 40, function() end)
local alone = seconds() - a
local got, why, parts
Calc.run{ module = "sums", name = "roots", args = { 3e6, 40 }, title = "Roots", owner = "test", done = function(r, w) got, why = r, w end }
turn(0.05, function() return false end)
longest = 0
turn(20, function()
    local w = Work.of("test") w = w[1] or w
    if w and w.part and w.part > 0 then parts = math.max(parts or 0, w.part) end
    return got or why
end)
check(got and got.sum == own.sum, "the same sum: " .. tostring(why))
check(got and got.text == "سلام\0ok" and got.list[3][1] == true and got.list[3][2] == false, "text and lists come over whole")
check(longest < 0.03, ("the screen stood still for %.1f ms"):format(longest * 1000))
check(parts and parts > 0.3 and parts < 1, "how far it is: " .. tostring(parts))
print(("calculation %.0f ms; the screen meanwhile %d rounds, longest %.2f ms"):format(alone * 1000, rounds, longest * 1000))
got, why = nil, nil
Calc.run{ module = "sums", name = "fault", done = function(r, w) got, why = r, w end }
turn(5, function() return why end)
check(got == nil and why and why:find("broken on purpose"), "a fault is told: " .. tostring(why))
local order, called = {}, false
local long = Calc.run{ module = "sums", name = "roots", args = { 3e6, 400 }, title = "Long", owner = "long", done = function() called = true end }
Calc.run{ module = "sums", name = "roots", args = { 10, 1 }, done = function() order[#order + 1] = 1 end }
Calc.run{ module = "sums", name = "roots", args = { 10, 1 }, done = function() order[#order + 1] = 2 end }
turn(0.05, function() return false end)
a = seconds()
long:cancel()
turn(10, function() return order[2] end)
check(order[1] == 1 and order[2] == 2, "one after the other")
check(not called and seconds() - a < 1, "a cancelled one ends soon and tells nobody")
check(not Calc.state(), "nothing left")
G_reader_settings = { isFalse = function(_, k) return k == "kos_calc_apart" end, readSetting = function() end, saveSetting = function() end }
got = nil
Calc.run{ module = "sums", name = "roots", args = { 3e6, 40 }, done = function(r) got = r end }
check(got and got.sum == own.sum, "without a thread: the same, at once")
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
