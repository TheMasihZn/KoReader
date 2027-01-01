-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The master record in a running UniOS: what programs write is seen, the question comes, the program shows it all.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Registry = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local FileGate, FileWatch = require("apps/kos/filegate"), require("apps/kos/filewatch")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function find(widget, words, depth)
    if type(widget) ~= "table" or (depth or 0) > 14 then return end
    if type(widget.text) == "string" and widget.text:find(words, 1, true) then return widget end
    for i = 1, #widget do
        local hit = find(widget[i], words, (depth or 0) + 1)
        if hit then return hit end
    end
end
local function top() return UIManager:getTopmostVisibleWidget() end
local function press(where, words)
    local b = find(where, words)
    check(b and b.callback, "button " .. words)
    if b and b.callback then b.callback() end
end
check(FileGate.installed and not FileGate.failed, "the gate is there")
local root = FileWatch.root
for i = #FileGate.place.free, 1, -1 do if FileGate.place.free[i] == "/tmp" then table.remove(FileGate.place.free, i) end end -- OUT may lie there
local save = assert(loadstring([[ local p, s = ... local f, e = io.open(p, "wb") if not f then io.stderr:write("SAVE ", tostring(e), "\n") return false end f:write(s) f:close() return true ]], "@plugins/music.koplugin/main.lua"))
local steps = {}
local function add(after, f) steps[#steps + 1] = { after, f } end
add(4, function()
    check(FileWatch.record(), "the record was read")
    require("util").makePath(root .. "/music")
    check(save(root .. "/music/first.music", "do re mi"), "a program saves")
end)
add(3, function()
    check(FileWatch.dialog and not FileGate.raw.attributes(root .. "/music/first.music"), "the question comes, and nothing is written yet")
    shot("question")
    press(FileWatch.dialog, "Always in Q/music")
end)
add(5, function()
    check(FileGate.raw.attributes(root .. "/music/first.music", "size") == 8, "after the yes it is there")
    local v = FileWatch.record().state[FileGate.path(root .. "/music/first.music")]
    check(v and v.program == "music" and v.size == 8, "and in the record")
    save(root .. "/music/second.music", "fa sol")
    for _, a in ipairs(Registry:getApps()) do if a.id == "masterrecord" then Registry:launch(a, { force = true }) end end
end)
add(4, function()
    local win = W.list[#W.list]
    check(FileWatch.dialog == nil, "no second question")
    check(find(win, "first.music") and find(win, "second.music"), "both are in the list")
    check(find(win, "only in memory"), "memory is said")
    shot("program")
    press(win, "Write now")
end)
add(1, function()
    local win = W.list[#W.list]
    check(find(win, "Everything is on permanent storage"), "written")
    local files = 0
    for name in FileGate.raw.dir(root .. "/masterRecord") do if name:match("%.record$") then files = files + 1 end end
    check(files == 1, "one part: " .. files)
    press(win, "Permissions")
end)
add(1, function()
    check(find(top(), "Q/music · may write"), "the permission is in the list")
    shot("permissions")
    press(top(), "Q/music · may write")
end)
add(1, function() press(top(), "may not write") end)
add(1, function()
    check(not save(root .. "/music/third.music", "x"), "taken back")
    UIManager:close(top())
    press(W.list[#W.list], "Size of a part")
end)
add(1, function()
    shot("size")
    press(top(), "64 KB")
end)
add(1, function()
    check(FileWatch.record().threshold == 65536, "the size of a part, live")
    press(W.list[#W.list], "When to write")
end)
add(1, function() press(top(), "Only when I say so") end)
local GADGET = assert(loadstring("local c = ... local r = os.execute(c) return r", "@plugins/dice.koplugin/main.lua"))
add(1, function() check(not GADGET("echo x > '" .. root .. "/byShell'"), "a command that writes is stopped") end)
add(3, function()
    check(FileWatch.dialog and find(FileWatch.dialog, "run a command") and find(FileWatch.dialog, "byShell"), "the question shows the command")
    shot("command")
    press(FileWatch.dialog, "Only this time")
end)
add(1, function()
    GADGET("echo x > '" .. root .. "/byShell'")
    check(FileGate.raw.attributes(root .. "/byShell", "size") == 2, "after the yes it runs")
end)
add(5, function()
    local v = FileWatch.record().state[FileGate.path(root .. "/byShell")]
    check(v, "and its file is in the record")
end)
-- ALM's chronicle after an earlier "Never": no answer is lost, one tap brings them to their place
local almfile, almwait
local function almtext(p) local f = FileGate.raw.open(p, "rb") local t = f and f:read("*a") or "" if f then f:close() end return t end
local function lines(p) return select(2, almtext(p):gsub("\n", "")) end
add(1, function()
    FileGate.refuse("alm", root .. "/alm", "asked")
    FileGate.raw.mkdir(root .. "/alm")
    almfile = require("apps/kos/chronicle").path(root, G_reader_settings:readSetting("q_device_id") or require("device").model)
    almwait = require("datastorage"):getSettingsDir() .. "/alm.waiting.jsonl"
    local f = FileGate.raw.open(almfile, "wb") f:write('{"kind":"note","note":"old"}\n') f:close()
    UIManager:broadcastEvent(require("ui/event"):new("AlmGlance"))
end)
add(1, function()
    check(lines(almfile) == 1 and lines(almwait) == 1, "ALM's answer waits, the chronicle is as it was")
    check(FileWatch.dialog and find(FileWatch.dialog, "answered with Never"), "the reason is said")
    shot("almNever")
    press(FileWatch.dialog, "Leave it so")
    UIManager:broadcastEvent(require("ui/event"):new("AlmGlance"))
end)
add(1, function()
    check(not FileWatch.dialog and lines(almwait) == 2, "left so: kept without another question")
    FileGate.refuse("alm", root .. "/alm", "asked")
    UIManager:broadcastEvent(require("ui/event"):new("AlmGlance"))
end)
add(1, function() press(FileWatch.dialog, "Allow it in Q/alm") end)
add(1, function()
    check(almtext(almfile):find('"note":"old"', 1, true) and lines(almfile) == 4 and almtext(almwait) == "", "allowed: old line and all answers are there")
    UIManager:broadcastEvent(require("ui/event"):new("AlmGlance"))
end)
add(1, function() check(lines(almfile) == 5 and not FileWatch.dialog, "and the next one goes straight in") end)
add(1, function()
    check(FileWatch.record().auto == false, "only when I say so")
    check(not FileGate.failed, "the gate had no error: " .. tostring(FileGate.failed))
    log(n .. " checks, " .. failed .. " failed")
    UIManager:quit(failed == 0 and 0 or 1)
end)
local function go()
    local s = table.remove(steps, 1)
    if not s then return end
    UIManager:scheduleIn(s[1], function()
        local ok, err = xpcall(s[2], debug.traceback)
        if not ok then log("ERROR", err) UIManager:quit(1) return end
        go()
    end)
end
go()
