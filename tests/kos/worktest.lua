-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- apps/kos/work.lua: state and progress of everything that is worked on.  luajit tests/kos/worktest.lua
package.path = "frontend/?.lua;" .. package.path
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local Work = require("apps/kos/work")
check(not package.loaded["ui/uimanager"], "no part of the UI at load")
local now, ticks, later = 100, {}, {}
Work._now = function() return now end
Work._ticks = function(pid) return ticks[pid] end
Work._later = function(_s, f) later[#later + 1] = f end
Work.sources.files, Work.sources.pieces, Work.sources.models = nil, nil, nil
local function only() local l = Work.list() return l[1], #l end

local w = Work.start{ key = "a", owner = "wall", title = "Table", state = "calculating" }
for i = 1, 50 do w:progress(i, 200, "Bending") end
now = 110
local s = only()
check(s.part == 0.25 and s.step == "Bending" and s.state == "calculating", "how far")
w:progress(100, 200) now = 120 s = only()
check(math.abs(s.left - 40) < 1e-6, "what is left, from the speed since the first look")
check(#Work.of("wall") == 1 and #Work.of("docs") == 0, "by program")
now = 139 check(only().state == "calculating", "quiet for 19 s")
now = 141 check(only().state == "stuck", "quiet for more than 20 s")
Work.long(15000, "Table") check(only().state == "calculating", "nobody could move while UniOS stood still") check(Work.stood.seconds == 15, "kept")
w:progress(101, 200) check(only().state == "calculating", "goes on")
w:set("waiting", "for the microphone") now = 400 check(only().state == "waiting", "who waits is never stuck")
w:fail("full") s = only() check(s.state == "failed" and s.why == "full", "failed stays") w:finish()
now = 1100 check(select(2, only()) == 0, "but not for ever")

local p = Work.start{ key = "p", owner = "truth", pid = 7 }
ticks[7] = 5 only() now = 1102 ticks[7] = 9 check(only().state == "calculating", "a process that works")
now = 1104 check(only().state == "waiting", "one that does not")
p.state = "calculating" now = 1130 check(only().state == "stuck", "one that should")
local old = p p = Work.start{ key = "p", owner = "truth" } old:finish() check(select(2, only()) == 1, "an old one does not end the new one") 
now = 1300 check(only().state == "calculating", "without process and progress nobody can tell") p:finish()

G_reader_settings = { data = {}, readSetting = function(t, k) return t.data[k] end, saveSetting = function(t, k, v) t.data[k] = v end }
local c = Work.start{ key = "c", usual = "start" } check(not only().part, "the first time nobody knows") now = now + 10 c:finish()
c = Work.start{ key = "c", usual = "start" } now = now + 5 s = only() check(s.part == 0.5 and s.left == 5, "as long as the last time")
now = now + 50 check(only().part == Work.GUESS and only().left == 0, "a guess is never done") c:cancel() check(Work.usual("start") == 10, "given up says nothing")

local told = 0
local stop = Work.watch(function() told = told + 1 end)
local function run() local l = later later = {} for _, f in ipairs(l) do f() end end
run() told = 0
local r = Work.start{ key = "r", read = function() return 3, 4, "x" end } check(only().part == 0.75, "from another Lua state")
run() run() run() check(told == 1, "told once for one change") r:finish() run() check(told == 2, "and for the end") run() check(#later == 0, "then nothing runs") stop()
local f = Work.parse("DJAI\tcalculating\tVocals\t3\t12\t77\tdjai\n")
check(f.title == "DJAI" and f.done == 3 and f.total == 12 and f.pid == 77 and f.owner == "djai", "a line of another process")
check(not Work.parse("") and Work.parse("x\t\t\t\t\t5").step == nil, "half a line")
local t = os.clock() local z = Work.start{ key = "z" } for i = 1, 1e6 do z:progress(i, 1e6) end
print(("%.3f s for a million calls"):format(os.clock() - t))
print(n .. " checks, " .. failed .. " failed") os.exit(failed == 0 and 0 or 1)
