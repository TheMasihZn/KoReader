-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- The master record and the gate (apps/kos/masterrecord.lua, filegate.lua, filewatch.lua).
    <koreader-linux>/luajit tests/kos/masterrecordtest.lua --lfs=<koreader-linux>/libs/libkoreader-lfs.so
The gate works on real files in a temporary folder; without lfs only the record itself is tested. ]]
package.path = "frontend/?.lua;" .. package.path
unpack = unpack or table.unpack
table.maxn = table.maxn or function(t) local m = 0 for k in pairs(t) do if type(k) == "number" and k > m then m = k end end return m end
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end

local MasterRecord = require("apps/kos/masterrecord")
local QState = require("apps/kos/qstate")
local memfs = dofile("tests/kos/memfs.lua")
local clock = 1000
local function new(fs, o)
    o = o or {}
    return MasterRecord.new{ fs = fs, dir = "/Q/masterRecord", instance = o.instance or "fold", clock = function() clock = clock + 1 return clock end,
        threshold = o.threshold, auto = o.auto }
end
local function open(fs, o) local r = new(fs, o) while r:load() do end return r end
local function v(size, program, at) return { size = size, at = at or size, program = program } end
local function text(state) return QState.encode(state) end

---------------------------------------------------------------- the record
local fs = memfs()
local r = open(fs, { threshold = 2000 })
check(r:note("/Q/a", v(1, "music"), "create", "music").did == "create", "a new file")
check(r:note("/Q/a", v(1, "music"), "change", "music") == nil, "nothing changed, no line")
r:note("/Q/a", v(2, "music"), "change", "music")
check(#r.memory == 1 and r.memory[1].did == "create" and r.memory[1].new.size == 2, "two changes in memory are one line")
r:note("/Q/a", v(3, "music"), "change", "dice")
check(#r.memory == 2 and r.memory[2].old.size == 2 and r.memory[2].program == "dice", "another program has its own line")
check(next(fs.files) == nil, "only in memory until it is written")
check(r:write() and #r.memory == 0 and #r.parts == 1, "written")
check(fs.files["/Q/masterRecord/fold-000000000001.record"]:match("^%-%-%-record\nfrom: 1\ninstance: fold\ntype: masterRecord\n%-%-%-\n{"), "a .record with its header")
r:note("/Q/a", nil, "remove", "music")
check(r.files == 0 and r.state["/Q/a"] == nil, "gone")
r:write()
for i = 1, 60 do r:note("/Q/f" .. i, v(i, "p"), "create", "p") end
check(r:full() and r:partsInMemory() > 1, "over the threshold")
r:write()
local many = #r.parts
check(many > 3, "divided into parts")
for _, p in ipairs(r.parts) do
    check(p.size <= 2000 and #fs.files["/Q/masterRecord/" .. p.file] == p.size, "no part over the threshold: " .. p.file)
end
local again = open(fs, { threshold = 2000 })
check(text(again.state) == text(r.state) and again.files == 60 and again.phi == r.phi and #again.parts == many, "read again: the same")
again:note("/Q/new", v(5, "p"), "create", "p")
check(again.memory[1].phi == r.phi + 1, "the count goes on")
local recent = again:recent(5)
check(#recent == 5 and recent[1].path == "/Q/new" and recent[2].path == "/Q/f60" and recent[5].path == "/Q/f57", "the newest first")

-- State(n − 1) = State(n) − 𝛛(n), through all lines back to nothing
local back = {}
for p, x in pairs(again.state) do back[p] = x end
for _, rec in ipairs(again:recent(1000)) do back[rec.path] = rec.old end
check(next(back) == nil, "minus every change is the empty state")

-- a threshold changed live
again:setThreshold(1200)
check(#again.parts > many, "a lower threshold divides the parts that are there")
for _, p in ipairs(again.parts) do check(p.size <= 1200, "small enough: " .. p.size) end
again:write()
local third = open(fs, { threshold = 1200 })
check(third.files == 61 and text(third.state) == text(again.state), "nothing lost by dividing")
third:setThreshold(100000)
for i = 1, 60 do third:note("/Q/g" .. i, v(i, "p"), "create", "p") end
check(not third:full() and third:partsInMemory() == 1, "a higher threshold keeps more in one part")

-- a power cut: half a line, and a division that was cut short
local cut = memfs()
local c = open(cut, { threshold = 2000 })
for i = 1, 5 do c:note("/Q/f" .. i, v(i, "p"), "create", "p") end
c:write()
local file = "/Q/masterRecord/" .. c.parts[1].file
local whole = cut.files[file]
cut.files[file] = whole:sub(1, -20)
local d = open(cut, { threshold = 2000 })
check(d.files == 4 and d.damaged == 1, "half a line is not used")
d:note("/Q/after", v(9, "p"), "create", "p")
d:write()
check(open(cut).files == 5, "the next line is not glued to it")
cut.files[file] = whole
cut.files["/Q/masterRecord/fold-000000000003.record"] = "---record\ntype: masterRecord\n---\n" .. whole:match("({\"phi\":3.*)$")
d = open(cut)
check(d.files == 5 and text(d.state) == text(c.state), "lines that are there twice count once")
cut.files["/Q/masterRecord/tab-000000000001.record"] = "---record\n---\n" .. '{"phi":1,"by":"tab","cmd":1,"op":"set","path":"/x","new":{"size":1}}\n'
check(open(cut).files == 5, "another device's record is its own")

-- a storage that is full
local broken = memfs()
local b = open(broken)
b:note("/Q/a", v(1), "create", "p")
local append, write = broken.append, broken.write
broken.write = function() return nil, "No space left on device" end
local ok, err = b:write()
check(ok == nil and err == "No space left on device" and #b.memory == 1, "it stays in memory when it can't be written")
broken.write, broken.append = write, append
check(b:write() and open(broken).files == 1, "and is written later")

---------------------------------------------------------------- the examples of the functions
local function examples(name, fn)
    local out = {}
    for l in io.lines("functions/" .. name .. ".function/" .. name .. ".output") do out[#out + 1] = l end
    local i = 0
    for l in io.lines("functions/" .. name .. ".function/" .. name .. ".input") do
        i = i + 1
        local got = fn(assert(QState.decode(l)))
        check(got == out[i], name .. " example " .. i .. ": " .. tostring(got))
    end
    check(i > 0 and i == #out, name .. " has as many answers as examples")
end
examples("masterRecord", function(e)
    local m = open(memfs(), { threshold = e.threshold })
    for _, s in ipairs(e.steps) do m:note(s.path, s.size and v(s.size, s.program), s.did, s.program) end
    local did, paths = {}, 0
    for i, rec in ipairs(m.memory) do did[i] = rec.did .. " " .. rec.path end
    for _ in pairs(m.state) do paths = paths + 1 end
    m:write()
    return QState.encode({ files = paths, lines = did, parts = #m.parts })
end)

local lib
for _, a in ipairs(arg) do lib = a:match("^%-%-lfs=(.*)$") or lib end
if not lib then
    print(n .. " checks, " .. failed .. " failed (without lfs: the gate was not tested)")
    os.exit(failed == 0)
end

---------------------------------------------------------------- the gate, on real files
local lfs = assert(package.loadlib(lib, "luaopen_lfs"))()
package.loaded["libs/libkoreader-lfs"] = lfs
local FileGate = require("apps/kos/filegate")
local top = os.tmpname()
os.remove(top)
lfs.mkdir(top)
for _, d in ipairs{ "Q", "Q/.q", "Q/music", "data", "data/settings", "app", "real" } do lfs.mkdir(top .. "/" .. d) end
local function raw(p, s)
    local f = (FileGate.raw and FileGate.raw.open or io.open)(p, s and "wb" or "rb")
    if not f then return nil end
    if s then f:write(s) else s = f:read("*a") end
    f:close()
    return s
end
raw(top .. "/Q/music/old.music", "old")
raw(top .. "/Q/music/keep.music", "keep")
local asked = 0
-- "/tmp" is a free place, so the test's own folder has another name in the gate's eyes
local function install()
    FileGate.install{ lfs = lfs, cwd = top .. "/app", data = top .. "/data", q = top .. "/Q" }
    for i = #FileGate.place.free, 1, -1 do if FileGate.place.free[i] == "/tmp" then table.remove(FileGate.place.free, i) end end
    FileGate.on_ask = function() asked = asked + 1 end
end
install()
local function program(name, code) return assert((loadstring or load)(code, "@plugins/" .. name .. ".koplugin/main.lua"))(top) end
local WRITE = [[ local top = ... return function(p, s, mode) local f, e = io.open(top .. p, mode or "wb") if not f then return nil, e end f:write(s) f:close() return true end ]]
local music, dice = program("music", WRITE), program("dice", WRITE)
local calls = program("music", [[ return { rename = function(a, b) local r = { os.rename(a, b) } return unpack(r) end, remove = function(a) local r = { os.remove(a) } return unpack(r) end,
    read = function(p) local f = io.open(p, "rb") if not f then return nil end local s = f:read("*a") f:close() return s end,
    mkdir = function(p) local r = { require("libs/libkoreader-lfs").mkdir(p) } return unpack(r) end } ]])
local function real(p) return raw(top .. p) end

check(music("/data/settings/music.lua", "x") and real("/data/settings/music.lua") == "x", "its own settings need no question")
check(FileGate.dirty[top .. "/data/settings/music.lua"].program == "music", "and are seen, with the program")
check(asked == 0, "no question yet")
check(music("/Q/music/a.music", "one"), "the program goes on")
check(asked > 0 and real("/Q/music/a.music") == nil, "but nothing is on permanent storage")
check(calls.read(top .. "/Q/music/a.music") == "one" and lfs.attributes(top .. "/Q/music/a.music", "size") == 3, "it reads its own copy")
check(music("/Q/music/a.music", " two", "ab") and calls.read(top .. "/Q/music/a.music") == "one two", "and goes on writing it")
local seen = {}
for name in lfs.dir(top .. "/Q/music") do seen[name] = true end
check(seen["a.music"] and seen["old.music"] and seen["."], "the folder shows it")
check(music("/Q/music/old.music", "+", "ab") and calls.read(top .. "/Q/music/old.music") == "old+" and real("/Q/music/old.music") == "old", "an old file is copied before it is changed")
check(music("/Q/music/b.tmp", "bbb") and calls.rename(top .. "/Q/music/b.tmp", top .. "/Q/music/b.music") and calls.read(top .. "/Q/music/b.music") == "bbb", "written beside and renamed")
check(calls.read(top .. "/Q/music/b.tmp") == nil, "the first name is gone")
local gone, why, code = calls.remove(top .. "/Q/music/keep.music")
check(gone == nil and why:find("Permission denied") and code == 13 and real("/Q/music/keep.music") == "keep", "deleting what is really there is refused")
check(calls.mkdir(top .. "/Q/music/new") and lfs.attributes(top .. "/Q/music/new", "mode") == "directory" and music("/Q/music/new/c.music", "c"), "a new folder is held too")
check(FileGate.raw.attributes(top .. "/Q/music/new", "mode") == nil, "and isn't there")
check(program("qsettings", WRITE)("/Q/music/new/part", "p") and real("/Q/music/new/part") == "p", "a part of the system may write, also into a folder that was only held")
local no_folder, message = music("/Q/none/x", "x")
check(no_folder == nil and message:find("No such file"), "a folder that isn't there: the usual error")
local w = FileGate.waiting()
check(#w == 1 and w[1].program == "music" and w[1].folder == top .. "/Q/music" and #w[1].files == 4 and w[1].wish, "one question for the program and the folder")

-- UniOS ends and starts again: what is held is still there
FileGate.uninstall(lfs)
check(real("/Q/music/a.music") == nil, "still not written")
install()
check(#FileGate.waiting() == 1 and #FileGate.waiting()[1].files == 4, "the question is still there after a new start")

FileGate.dirty = {}
local yes, count, bad = FileGate.allow("music", top .. "/Q/music", "asked")
check(yes and count == 4 and #bad == 0 and real("/Q/music/a.music") == "one two" and real("/Q/music/old.music") == "old+" and real("/Q/music/new/c.music") == "c", "yes puts all in place")
check(FileGate.dirty[top .. "/Q/music/a.music"].before == false and FileGate.dirty[top .. "/Q/music/old.music"].before.size == 3, "and the record knows what was there")
check(#FileGate.waiting() == 0, "nothing waits any more")
local left = 0
for name in lfs.dir(top .. "/data/held") do if name ~= "." and name ~= ".." and name ~= "list.tsv" then left = left + 1 end end
check(left == 0, "no copies left")
check(music("/Q/music/d.music", "d") and real("/Q/music/d.music") == "d", "from now on without a question")
check(calls.remove(top .. "/Q/music/keep.music") and real("/Q/music/keep.music") == nil, "deleting works now")
check(dice("/Q/music/dice", "d") and real("/Q/music/dice") == nil, "the permission is only for this program")
FileGate.refuse("dice", top .. "/Q/music", "asked")
check(#FileGate.waiting() == 0 and calls.read(top .. "/Q/music/dice") == nil, "no throws the copy away")
local refused, denied = dice("/Q/music/dice", "d")
check(refused == nil and denied:find("Permission denied"), "and the program is told")
local no = FileGate.refusal("dice", top .. "/Q/music/dice")
check(denied:find("Master record") and no.folder == top .. "/Q/music" and no.why == "asked" and not FileGate.refusal("music", top .. "/Q/music/a"), "with the reason, which can be asked for")
-- ALM's chronicle after a "Never" (functions/almChronicle.function): nothing is lost, and a yes brings all lines to their place
local Chronicle = require("apps/kos/chronicle")
local chronicle, waiting = top .. "/Q/music/fold.chronicle.jsonl", top .. "/data/settings/alm.waiting.jsonl"
raw(chronicle, '{"ts":"2026-12-30T00:00:00Z","kind":"note","note":"old"}\n')
local function keep(note) return FileGate.as("dice", function() return Chronicle.keep(chronicle, waiting, { kind = "note", note = note }) end) end
local ok1, why1, kept1 = keep("one")
check(ok1 == nil and why1:find("Permission denied") and kept1, "a chronicle that may not be written: the line is kept")
keep("two")
local function notes() local o = {} for i, e in ipairs(Chronicle.read(chronicle, waiting)) do o[i] = e.note end return table.concat(o, " ") end
check(notes() == "old one two" and not real("/Q/music/fold.chronicle.jsonl"):find("one"), "and read after the older ones")
FileGate.allow("dice", top .. "/Q/music", "asked")
check(FileGate.as("dice", function() return Chronicle.flush(chronicle, waiting) end) and real("/data/settings/alm.waiting.jsonl") == nil and notes() == "old one two", "a yes puts them behind the old lines")
check(keep("three") == true and notes() == "old one two three" and select(2, real("/Q/music/fold.chronicle.jsonl"):gsub("\n", "")) == 4, "and it goes on")
FileGate.refuse("dice", top .. "/Q/music", "asked")
-- a program makes its own folder in Q and saves in it
check(program("dice", [[ local top = ... return function(p) local ok = require("libs/libkoreader-lfs").mkdir(top .. p) return ok end ]])("/Q/diceNew") and #FileGate.waiting() == 1 and FileGate.waiting()[1].folder == top .. "/Q/diceNew" and not FileGate.waiting()[1].wish, "a new folder is asked about by its own name")
check(dice("/Q/diceNew/one", "1") and #FileGate.waiting() == 1 and #FileGate.waiting()[1].files == 1, "with a file in it: still one question")
FileGate.allow("dice", top .. "/Q/diceNew", "asked")
check(real("/Q/diceNew/one") == "1" and #FileGate.waiting() == 0, "one yes for the folder and what is in it")
FileGate.refuse("dice", "/", "list")
FileGate.refuse("UniOS", "/", "list")
check(not program("gestures", WRITE)("/Q/x", "x"), "a no to the system counts for its parts")
FileGate.allow("UniOS", "/", "list")
check(dice("/data/settings/dice.lua", "x"), "never everywhere still leaves a program its settings")
FileGate.uninstall(lfs)
install()
check(music("/Q/music/e", "e") and real("/Q/music/e") == "e" and not dice("/Q/music/dice", "d"), "the answers are still there after a new start")
FileGate.forget("music", top .. "/Q/music")
check(music("/Q/music/f", "f") and real("/Q/music/f") == nil, "a permission can be taken back")
check(FileGate.once("music", top .. "/Q/music") == 1 and real("/Q/music/f") == "f" and music("/Q/music/g", "g") and real("/Q/music/g") == nil, "only this time")
FileGate.discard("music", top .. "/Q/music")
check(music("/data/settings/filePermissions.tsv", "music\t/\tallow\t\t1\n") == nil, "no program gives itself a permission")
check(music("/Q/../Q/music/../../real/x", "x") and real("/real/x") == nil and #FileGate.waiting() == 1 and FileGate.waiting()[1].folder == top .. "/real", "a way around by .. is seen")
FileGate.discard("music", top .. "/real")
FileGate.chosen(top .. "/real/picked")
check(music("/real/picked", "p") and real("/real/picked") == "p", "a name picked in Save as is the permission")
check((function() local f = io.open(top .. "/real/system", "wb") f:write("s") f:close() return real("/real/system") == "s" end)(), "the system itself")
FileGate.as("updates", function() local f = io.open(top .. "/Q/pack", "wb") f:write("p") f:close() end, { device = "tab" })
check(real("/Q/pack") == nil and FileGate.waiting()[1].program == "updates", "work done for a program has its name")
FileGate.allow("updates", top .. "/Q", "automatic updates")
check(real("/Q/pack") == "p", "and its permission")
check(calls.read(top .. "/nothing") == nil and io.open(top .. "/nothing") == nil, "reading what isn't there")
check(FileGate.failed == nil, "the gate had no error of its own: " .. tostring(FileGate.failed))
-- an error inside lets the call through
local held = FileGate.held
FileGate.held = nil
check(music("/data/settings/through", "t") and real("/data/settings/through") == "t", "an error in the gate stops nobody")
FileGate.held, FileGate.failed = held, nil

---------------------------------------------------------------- both together, with a pretended clock
local queue = {}
package.loaded["ui/uimanager"] = { scheduleIn = function(_, _s, f) queue[#queue + 1] = f end, nextTick = function(_, f) queue[#queue + 1] = f end, quit = function() end }
package.loaded["logger"] = { warn = function(...) print("WARN", ...) failed = failed + 1 end }
local settings = {}
G_reader_settings = { readSetting = function(_, k) return settings[k] end, saveSetting = function(_, k, x) settings[k] = x end }
local FileWatch = require("apps/kos/filewatch")
FileWatch.root = top .. "/Q"
FileWatch.ask = function() end
local function run() while #queue > 0 do table.remove(queue, 1)() end end
FileGate.allow("music", top .. "/Q", "test")
FileGate.raw.mkdir(top .. "/Q/Apps") FileGate.raw.mkdir(top .. "/Q/Apps/linux")
raw(top .. "/Q/Apps/linux/made", "by a Linux program")
music("/Q/music/seen.music", "s")
FileWatch.start()
run()
local m = FileWatch.record()
check(m and m.state[top .. "/Q/Apps/linux/made"].program == "linux", "a file that came past the gate is found, with its folder's program")
check(m.state[top .. "/Q/music/seen.music"].program == "music", "and one that passed it has its program")
check(m.state[top .. "/data/settings/filePermissions.tsv"] == nil and m.state[top .. "/data/held/list.tsv"] == nil, "the gate's own files are no news")
check(#m.memory == 0 and #m.parts == 1, "written by itself")
music("/Q/music/t.tmp", "t")
calls.rename(top .. "/Q/music/t.tmp", top .. "/Q/music/t.music")
music("/Q/music/gone", "x")
calls.remove(top .. "/Q/music/gone")
music("/Q/music/a.music", "changed", "wb")
calls.rename(top .. "/Q/music/d.music", top .. "/Q/music/d2.music")
FileWatch.settle()
local got = {}
for _, rec in ipairs(m.memory) do got[rec.path:match("[^/]*$")] = rec end
check(got["t.music"] and got["t.music"].did == "create" and not got["t.tmp"], "written beside and renamed: one new file")
check(not got["gone"], "made and gone again: no line")
check(got["a.music"].did == "change" and got["a.music"].old.size == 7 and got["a.music"].new.size == 7, "changed, with the same size in the same second")
local ffi = require("ffi")
ffi.cdef("int fork(void); int waitpid(int, int *, int); void _exit(int);")
local pid = ffi.C.fork()
if pid == 0 then
    music("/Q/music/child", "from a child")
    ffi.C._exit(0)
end
ffi.C.waitpid(pid, nil, 0)
FileWatch.settle()
check(m.state[top .. "/Q/music/child"] and m.state[top .. "/Q/music/child"].program == "music", "a child process is recorded with its program")
check(got["d2.music"].did == "move" and got["d2.music"].from == top .. "/Q/music/d.music" and got["d.music"].did == "remove", "moved")
FileWatch.setAuto(false)
run()
raw(top .. "/Q/Apps/linux/more", "x")
FileGate.raw.remove(top .. "/Q/Apps/linux/made")
local news
FileWatch.look(function(k) news = k end)
run()
check(news == 2 and m.state[top .. "/Q/Apps/linux/made"] == nil and #m.memory > 0, "found and gone; only in memory when the user wants to say so")
FileWatch.leave()
check(#m.memory > 0, "leaving doesn't write either then")
check(FileWatch.write() and #m.memory == 0, "write now")
local whole_state = text(m.state)
check(text(open({ list = function() local o = {} for name in FileGate.raw.dir(top .. "/Q/masterRecord") do o[#o + 1] = name end return o end,
    read = function(p) return raw(top .. "/Q/masterRecord/" .. p:match("[^/]*$")) end }, { instance = m.instance }).state) == whole_state, "read again from storage: the same")

-- commands
local sh = program("gadget", [[ return { run = function(c) local a = os.execute(c) return a end, open = function(c) local p, e = io.popen(c) if not p then return nil, e end local t = p:read("*a") p:close() return t end } ]])
for command, want in pairs{ ["ls -la /sdcard | sort"] = true, ["am start -n a/.B >/dev/null 2>&1 &"] = true, ["logcat -d -v time -t 3000 2>&1"] = true,
    ["settings get global adb_wifi_enabled 2>/dev/null"] = true, ["kill -9 12 2>/dev/null"] = true, ["cat a > b"] = false, ["cp -r a b"] = false, ["am start x; rm -r /sdcard"] = false,
    ["am startservice --esa ARGS '-c,mkdir -p /sdcard/Q/voice && t=$(x) >> /sdcard/Q/t'"] = false, ["rclone copy a b >/dev/null 2>&1 &"] = false, ["sleep 1 & rm x"] = false } do
    check(FileGate.harmless(command) == want, "leaves the files alone or not: " .. command)
end
local made = top .. "/Q/Apps2/made by shell"
FileGate.raw.mkdir(top .. "/Q/Apps2")
local touch = "echo hello > '" .. made .. "'"
check(sh.open("echo hi") == "hi\n", "a command that only reads runs")
check(not sh.run(touch) and not FileGate.raw.attributes(made, "mode"), "any other one is stopped")
local g = FileGate.waiting()
check(#g == 1 and g[1].program == "gadget" and g[1].folder == FileGate.SHELL and g[1].wish == touch, "and waits with its text")
check(not sh.open("tee '" .. made .. "' </dev/null"), "popen too")
sh.run(touch)
check(FileGate.mayRun("gadget", touch) == "ask" and FileGate.mayRun("gadget", "ls") == "allow" and FileGate.mayRun("qui", touch) == "allow" and FileGate.mayRun("llm", touch) == "ask", "mayRun only answers")
FileGate.once("gadget", FileGate.SHELL)
check(#FileGate.waiting() == 0 and sh.run(touch) and FileGate.raw.attributes(made, "size") == 6, "once more after 'only this time'")
run()
local named = m.state[made]
check(named, "found by the look afterwards")
local by
for _, rec in ipairs(m:recent(50)) do if rec.path == made then by = rec.program end end
check(by == "gadget", "with the program that ran the command: " .. tostring(by))
check(not sh.run(touch), "the next time it is asked again")
FileGate.refuse("gadget", FileGate.SHELL, "")
check(not sh.run(touch) and #FileGate.waiting() == 0 and sh.open("echo hi") == "hi\n", "never: no question, and reading still works")
FileGate.allow("gadget", FileGate.SHELL, "")
check(sh.run(touch), "always")
check(FileGate.verdict("gadget", top .. "/Q/music/x") == "ask", "a yes for commands is none for files")
-- an answer that an Android screen wrote into the list
raw(top .. "/data/settings/filePermissions.tsv", raw(top .. "/data/settings/filePermissions.tsv") .. "GIMP\t" .. top .. "/Q\tallow\tasked\t1700000000\n")
check(FileGate.verdict("GIMP", top .. "/Q/pictures/a.png") == "allow", "an answer from Android counts at once")
-- and a note of a Linux program that has ended (FileGate.kt, changed)
raw(top .. "/Q/pic.png", "png")
raw(top .. "/data/held/children.tsv", "GIMP\t\t\t" .. (FileGate.raw.attributes(top .. "/Q/pic.png", "modification") + 1) .. "\t" .. top .. "/Q/pic.png\n")
FileWatch.settle()
check(m.state[top .. "/Q/pic.png"] and m.state[top .. "/Q/pic.png"].program == "GIMP", "a Linux program's file has its name")
local lines = #m.memory
raw(top .. "/data/held/children.tsv", "OTHER\t\t\t" .. (FileGate.raw.attributes(top .. "/Q/pic.png", "modification") + 1) .. "\t" .. top .. "/Q/pic.png\n")
FileWatch.settle()
check(#m.memory == lines, "a file whose line is right gets no second one")
check(FileWatch.owner("Music/DJAI/Song/bass.wav") == "djai" and FileWatch.owner("lockScreen/face.json") == "lockscreen" and FileWatch.owner("music/a") == nil, "folders of Android screens")
check(select("#", FileGate.as("sync", function() return nil, "why" end)) == 2, "nil and a reason both come back")
-- a plugin stays on the stack: no tail calls in its source
local KeepCaller = require("apps/kos/keepcaller")
for from, to in pairs{
    ["return f(x)"] = "return KEEP_CALLER( f(x))", ["return x"] = "return x", ["return"] = "return", ["return {f(x)}"] = "return {f(x)}",
    ["if a then return f(x) -- end\nelse return g'(' end"] = "if a then return KEEP_CALLER( f(x)) -- end\nelse return KEEP_CALLER( g'(') end",
    ["return function() return f(x); end"] = "return function() return KEEP_CALLER( f(x)); end",
    ["return f(function() return g(1) end)"] = "return KEEP_CALLER( f(function() return KEEP_CALLER( g(1)) end))",
    ["repeat return f{a;b} until x"] = "repeat return KEEP_CALLER( f{a;b}) until x",
    ["local s = [==[ return f(x) ]==] --[[ return ]] return f [[end]]"] = "local s = [==[ return f(x) ]==] --[[ return ]] return KEEP_CALLER( f [[end]])",
    ["return a, 'it\\'s end', f(x)"] = "return KEEP_CALLER( a, 'it\\'s end', f(x))",
} do check(KeepCaller.rewrite(from) == to, "rewritten: " .. from .. " / " .. KeepCaller.rewrite(from)) end
FileGate.raw.mkdir(top .. "/app/tail.koplugin")
raw(top .. "/app/tail.koplugin/main.lua", "local o = require('tailopen') return { save = function(p) return io.open(p, 'wb') end, deep = function(p) return o(p) end, three = function() return (function(...) return ... end)(1, nil, nil) end }")
raw(top .. "/app/tail.koplugin/tailopen.lua", "return function(p) return os.remove(p) end")
package.path = top .. "/app/tail.koplugin/?.lua;" .. package.path
KeepCaller.install()
local tail = KeepCaller.dofile(top .. "/app/tail.koplugin/main.lua")
tail.save(top .. "/Q/fromTail"):close()
check(not FileGate.raw.attributes(top .. "/Q/fromTail", "mode") and FileGate.waiting()[1].program == "tail", "a tail call doesn't hide the program")
tail.deep(top .. "/Q/pic.png")
check(FileGate.raw.attributes(top .. "/Q/pic.png", "mode") == "file", "neither in a file it requires")
check(select("#", tail.three()) == 3, "every value comes back")
FileGate.refuse("tail", "/", "")
-- the error inbox stands around every painting
local around = program("errorinbox", "return function(f, ...) local r = f(...) return r end")
FileWatch.settle()
around(function() local f = io.open(top .. "/Q/drawn", "wb") f:write("x") f:close() return true end)
check(FileGate.dirty[top .. "/Q/drawn"].program == "UniOS", "what is drawn is the system's, not the error inbox's")
around(music, "/data/settings/around", "x")
check(FileGate.dirty[top .. "/data/settings/around"].program == "music", "or the program's inside")
-- a program that asks for a new picture at once: what UniOS writes meanwhile is not the program's
local ui = { _repaint = function() local f = io.open(top .. "/Q/slowFrame", "wb") f:write("x") f:close() return true end }
ui.forceRePaint = function(self) self:_repaint() return true end
program("asker", "return function(ui) ui:forceRePaint() return true end")(ui)
check(FileGate.dirty[top .. "/Q/slowFrame"].program == "UniOS", "a slow frame's log is UniOS's, not the asker's")
ui._repaint = function() music("/Q/inPaint", "x") return true end
program("asker", "return function(ui) ui:forceRePaint() return true end")(ui)
check(not FileGate.dirty[top .. "/Q/inPaint"] or FileGate.dirty[top .. "/Q/inPaint"].program == "music", "a program that writes while it is painted is still found")
FileGate.raw.mkdir(top .. "/data/cache")
music("/data/cache/icon", "x")
check(FileGate.raw.attributes(top .. "/data/cache/icon", "size") == 1 and not FileGate.dirty[top .. "/data/cache/icon"], "UniOS's cache is written, but not recorded")
check(not FileGate.failed, "the gate had no error: " .. tostring(FileGate.failed))

FileGate.uninstall(lfs)
examples("filePermission", function(e)
    FileGate.install{ lfs = lfs, cwd = top .. "/app", data = "/s/data", q = "/s/Q" }
    FileGate.place.list = nil
    for _, a in ipairs(e.answers or {}) do
        if a.answer == "allow" then FileGate.allow(a.program, a.folder, "") else FileGate.refuse(a.program, a.folder, "") end
    end
    local v2 = e.command and FileGate.mayRun(e.program, e.command) or not e.command and FileGate.verdict(e.program, FileGate.path(e.path or ""))
    FileGate.uninstall(lfs)
    return v2
end)
os.execute("rm -rf '" .. top .. "'")
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0)
