-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- apps/kos/tasks.lua: who is who among the processes, and what the limits become.  luajit tests/kos/taskstest.lua
package.path = "frontend/?.lua;" .. package.path
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local Tasks = require("apps/kos/tasks")

local p = Tasks.parse("77 (a b) c) S 5 77 77 0 -1 4 1 2 3 4 250 50 9 9 20 0 3 0 100 5000 640 1 1")
check(p.pid == 77 and p.name == "a b) c" and p.state == "S" and p.ppid == 5 and p.ticks == 300 and p.pages == 640, "a line of stat")
check(Tasks.parse("") == nil and Tasks.parse(nil) == nil, "a process that is gone")

local PKG = "zn.masih.app"
local function proc(pid, ppid, ticks, ...) return { pid = pid, ppid = ppid, ticks = ticks, pages = 10, state = "S", args = { ... } } end
local tasks = Tasks.group({
    proc(1, 0, 5, PKG), proc(2, 0, 5, PKG .. ":reader"), proc(3, 0, 5, PKG .. ":djai"),
    proc(10, 2, 100, "/lib/libllamaserver.so", "-m", "/data/no_backup/bundled-model/gemma 3.gguf", "--alias", "local"),
    proc(11, 2, 7, "/lib/libwhispercli.so", "-m", "/x/ggml-small-q5_1.bin", "-f", "a.wav"),
    proc(20, 1, 1, "/lib/libproot.so", "-r", "/r", "-b", "/data/Paint:/unios/app", "/bin/bash", "/unios/app/.unios/start.sh"),
    proc(21, 20, 50, "/bin/bash", "start.sh"), proc(22, 21, 60, "python3", "main.py"),
    proc(30, 1, 1, "/lib/libproot.so", "-b", "/dev", "/bin/bash", "/opt/apkintellij/start.sh"), proc(31, 30, 9, "java"),
    proc(40, 2, 1, "/system/bin/sh"), proc(41, 40, 3, "top"),
}, PKG)
check(tasks["model:gemma 3.gguf"].title == "gemma 3" and tasks["model:gemma 3.gguf"].kind == "model", "a model by its file")
check(tasks["model:ggml-small-q5_1.bin"], "speech to text")
check(#tasks["program:Paint"].pids == 3 and tasks["program:Paint"].used[22] == 60, "a Linux program with all it started")
check(#tasks["program:IntelliJ"].pids == 2, "IntelliJ")
check(tasks["part:reader"].screen and tasks["part:"].screen and not tasks["part:djai"].screen and #tasks["part:reader"].pids == 1, "the parts, without what they started")
check(#tasks["other:sh"].pids == 2, "a shell and its program")

check(Tasks.share({ [1] = 100 }, { [1] = 200, [2] = 100 }, 1, 8) == 25, "200 ticks in a second of 8 cores")
check(Tasks.share({ [1] = 100 }, { [1] = 100 }, 0, 8) == 0, "no time went by")
check(Tasks.fit(1, "model", 8) == 5 and Tasks.fit(37, "model", 8) == 37 and Tasks.fit(30, "program", 8) == 25 and Tasks.fit(1, "part", 8, true) == 25
    and Tasks.fit(1, "program", 8) == 12.5 and Tasks.fit(300, "model", 8) == 100, "what a limit can be")

-- the fast cores are 7, then 4 to 6
local order = { 0, 1, 2, 3, 4, 5, 6, 7 }
local function rule(key, percent) local t = tasks[key] return { [key] = { percent = percent, kind = t.kind, text = t.text, screen = t.screen } } end
check(Tasks.rules(rule("model:gemma 3.gguf", 10), order) == "slice\t800\t1\t/gemma 3.gguf \n", "a model: by time")
check(Tasks.rules(rule("program:Paint", 25), order) == "tree\t2000\t3\t/Paint:/unios/app \n", "a program: the slow cores")
check(Tasks.rules(rule("part:reader", 12.5), order) == "own\t2000\tc0\t zn.masih.app:reader \n", "the screen: never less than two, the fast ones")
check(Tasks.rules(rule("program:Paint", 100), order) == "" and Tasks.rules({}, order) == "", "no limit, no rule")
check(Tasks.rules({ x = { percent = 20, kind = "other", text = "a\tb" } }, order) == "", "a name that would break the file")

local list = Tasks.sort{ { kind = "part", title = "a", running = true, share = 50 }, { kind = "model", title = "z", running = false }, { kind = "model", title = "b", running = true, share = 1 }, { kind = "model", title = "c", running = true, share = 9 } }
check(list[1].title == "c" and list[2].title == "b" and list[3].title == "z" and list[4].title == "a", "the order")

-- the examples of functions/taskLimits.function
local function lines(name) local out = {} for l in io.lines("functions/taskLimits.function/taskLimits." .. name) do out[#out + 1] = l end return out end
local inputs, outputs = lines("input"), lines("output")
check(#inputs == #outputs and #inputs > 0, "a line for every line")
for i, line in ipairs(inputs) do
    local kind, percent, count, text = line:match("^(%S+) ([%d.]+)%% of (%d+) cores, looks for (.*)$")
    local o = {}
    for c = 1, tonumber(count) do o[c] = c - 1 end
    local screen = kind == "screen"
    local made = Tasks.rules({ x = { percent = tonumber(percent), kind = screen and "part" or kind, screen = screen, text = text } }, o)
    check(made:gsub("\t", " | "):gsub("\n", "") == outputs[i] or made == "" and outputs[i] == "no rule", "example " .. i .. ": " .. made)
end

print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
