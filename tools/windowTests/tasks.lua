-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The Task manager: pretended processes of a phone, a limit set with the ruler, and that it reaches the process that keeps it.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Registry = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local Tasks = require("apps/kos/tasks")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end

local PKG, FOLDER = "zn.masih.app", OUT .. "/tasks-" .. TAG
os.execute("rm -rf '" .. FOLDER .. "'; mkdir -p '" .. FOLDER .. "/models/llm'; touch '" .. FOLDER .. "/models/llm/quiCommand-270m-q8.gguf'")
local began = require("ui/time").now()
local function processes()
    local s = require("ui/time").to_s(require("ui/time").now() - began)
    local function proc(pid, ppid, cores, mb, state, ...)
        return { pid = pid, ppid = ppid, ticks = math.floor(s * cores * 100), pages = mb * 256, state = state, args = { ... } }
    end
    return {
        proc(4200001, 1, 0.1, 210, "S", PKG), proc(4200002, 1, 0.3, 480, "S", PKG .. ":reader"), proc(4200003, 1, 0, 160, "S", PKG .. ":djai"),
        proc(4200010, 4200002, #Tasks.cores() * 0.4, 1080, "R", "/lib/libllamaserver.so", "-m", "/data/gemma-3-1b-it-Q4_K_M.gguf"),
        proc(4200020, 4200001, 0, 5, "T", "/lib/libproot.so", "-b", "/data/Paint:/unios/app"), proc(4200021, 4200020, 0, 90, "T", "python3"),
        proc(4200030, 4200001, 0.02, 6, "S", "/lib/libproot.so", "/opt/apkintellij/start.sh"), proc(4200031, 4200030, 0.5, 1900, "S", "java"),
    }
end
local shell = os.execute("command -v mksh >/dev/null") == 0 and "mksh" or "bash"
Tasks._device = { folder = FOLDER, shell = shell, package = PKG, models = { FOLDER .. "/models" }, processes = processes }

local function find(widget, words, depth)
    if type(widget) ~= "table" or (depth or 0) > 16 then return end
    if type(widget.text) == "string" and widget.text:find(words, 1, true) then return widget end
    for i = 1, #widget do
        local hit = find(widget[i], words, (depth or 0) + 1)
        if hit then return hit end
    end
end
local function part(widget, test, depth)
    if type(widget) ~= "table" or (depth or 0) > 16 then return end
    if test(widget) then return widget end
    for i = 1, #widget do
        local hit = part(widget[i], test, (depth or 0) + 1)
        if hit then return hit end
    end
end
local function top() return UIManager._window_stack[#UIManager._window_stack].widget end
local function menu()
    for i = #UIManager._window_stack, 1, -1 do
        local m = part(UIManager._window_stack[i].widget, function(w) return w.item_table and w.item_table[1] and w.item_table[1].mandatory end)
        if m then return m end
    end
end
local function row(words) for _, item in ipairs(menu().item_table) do if item.text:find(words, 1, true) then return item end end end
local function panel() return part(top(), function(w) return w.specs and w.items end) end
local function read(path) local f = io.open(path) local s = f and f:read("*a") if f then f:close() end return s end
local function send(kind, x, y, from)
    UIManager:sendEvent(Event:new("Gesture", { ges = kind, pos = Geom:new{ x = x, y = y, w = 0, h = 0 },
        start_pos = from and Geom:new{ x = from[1], y = from[2], w = 0, h = 0 }, relative = { x = 0, y = 0 }, distance = 0, time = require("ui/time").now() }))
end

local app
for _, a in ipairs(Registry:getApps()) do if a.id == "tasks" then app = a end end
check(app, "in the list of programs")
local Work = require("apps/kos/work")
local bend = Work.start{ key = "bend", owner = "docs", step = "Unpacking the pages", state = "loading", stop = function() STOPPED = true end }
bend:progress(0, 521)
local ear = Work.start{ key = "ear", owner = "telegram", title = "Telegram", state = "waiting", step = "For a message" }
local job = require("apps/kos/telegramnet").job(function() local t = os.clock() while os.clock() - t < 5 do end return true end, function() JOB = true end, { key = "job", owner = "wall", step = "Bending the grid" })
Work.start{ key = "broken", owner = "models", title = "Gemma" }:fail("full")
Work.folder = FOLDER .. "/work" -- what DJAI, a process of Android's side, writes
os.execute("mkdir -p '" .. Work.folder .. "'")
for name, pid in pairs{ alive = 1, gone = 4199999 } do
    local f = io.open(Work.folder .. "/" .. name .. ".work", "w")
    f:write("Hezar\tcalculating\tTaking the song apart\t420\t1000\t" .. pid .. "\tdjai\n")
    f:close()
end
Work.long(9400, "Endless table")
Registry:launch(app, { force = true })
local steps = {}
local function add(after, f) steps[#steps + 1] = { after, f } end
add(3.2, function()
    local first = menu().item_table[1]
    check(first.text == "gemma-3-1b-it-Q4_K_M" and first.mandatory:find("40 %", 1, true) and first.mandatory:find("GB", 1, true), "the working model comes first: " .. first.text .. " " .. first.mandatory)
    check(row("quiCommand").mandatory == "not running", "a model that does not run")
    check(row("Paint").mandatory:find("asleep", 1, true), "a program that sleeps")
    check(row("IntelliJ") and row("DJAI") and row("UniOS, this screen"), "programs and parts")
    check(row("Paint").mandatory:find("asleep", 1, true) and row("gemma").mandatory:find("calculating", 1, true) and row("DJAI").mandatory:find("waiting", 1, true), "what each is doing")
    check(row("UniOS, this screen").mandatory:find("stood still for 9 s", 1, true), "that UniOS stood still")
    local bars = part(top(), function(w) return w.works end)
    check(bars and bars.works[1].state == "failed", "what needs the user comes first")
    local function work(key) for _, w in ipairs(Work.list()) do if w.key == key then return w end end end
    check(work("job").state == "calculating" and work("job").part == nil, "a process beside UniOS calculates: " .. tostring(work("job") and work("job").state))
    check(work("file:alive.work").part == 0.42 and not work("file:gone.work") and not io.open(Work.folder .. "/gone.work"), "a song in DJAI; the file of an ended process is gone")
    bend:progress(200, 521)
    check(bars:renew(), "the same rows, other numbers")
    shot("list")
    BARS = bars
    local space = part(top(), function(w) return w.circles end) or part(W.list[#W.list], function(w) return w.circles end)
    check(space and #space.circles >= 1 and #space.dots > 60, "the bodies on the grid")
    local whole, before = 0, space.dots
    for i, c in ipairs(space.circles) do
        whole = whole + math.pi * c.r ^ 2
        for j = i + 1, #space.circles do local d = space.circles[j] check((c.cx - d.cx) ^ 2 + (c.cy - d.cy) ^ 2 >= (c.r + d.r) ^ 2, "no body over another") end
    end
    log(#space.circles .. " bodies, they cover " .. math.floor(100 * whole / space.dimen.w / space.dimen.h) .. " %")
    space:onTap(nil, { pos = Geom:new{ x = space.dimen.x + space.circles[1].cx, y = space.dimen.y + space.circles[1].cy, w = 0, h = 0 } })
    check(before == space.dots, "the picture stays")
end)
add(0.6, function()
    local p = panel()
    check(p, "the ruler")
    check(find(top(), "End it"), "End")
    shot("task")
    local c = p.items[1]
    local x, y = p.dimen.x + c.left + c.x + c.w / 2, p.dimen.y + c.top + c.y + c.h / 2
    send("touch", x, y)
    for i = 1, 5 do send("pan", x + i * c.w / 6, y, { x, y }) end
    send("pan_release", x + c.w * 5 / 6, y)
    log("dragged to " .. p.state.limit)
    check(p.state.limit < 100, "dragged")
    p:set(c, 20)
    shot("limit")
end)
add(1.5, function()
    local want = Tasks.rules({ x = { percent = 20, kind = "model", text = "/gemma-3-1b-it-Q4_K_M.gguf " } }, Tasks.cores())
    check(Tasks.limits()["model:gemma-3-1b-it-Q4_K_M.gguf"].percent == 20 and read(FOLDER .. "/rules") == want, "the limit is saved and the rule written")
    local pid = read(FOLDER .. "/pid")
    check(pid and (read("/proc/" .. pid:match("%d+") .. "/cmdline") or ""):find("tasklimit.sh", 1, true), "the process that keeps it runs")
    check(row("gemma").mandatory:find("at most 20 %", 1, true), "the list says it")
    find(top(), "End it").callback()
end)
add(0.5, function()
    check(find(top(), "What it has not saved is lost"), "it asks first")
    shot("end")
    UIManager:close(top())
    find(top(), "No limit").callback()
end)
add(1, function()
    check(not next(Tasks.limits()), "no limit any more")
    local pid = read(FOLDER .. "/pid"):match("%d+")
    check(not (read("/proc/" .. pid .. "/cmdline") or ""):find("tasklimit.sh", 1, true), "and no process for it")
    find(top(), "End it").callback()
    top().ok_callback() -- there are no such processes; the window closes
    UIManager:close(top())
    check(not find(W.list[#W.list], "End it"), "the window of an ended task closes")
    row("UniOS, this screen").callback()
end)
add(0.6, function()
    check(not find(top(), "End it"), "the screen itself cannot be ended")
    check(find(top(), "stood still"), "and says when it stood still")
    shot("screen")
    W.list[#W.list]:close()
    check(JOB, "the process is over")
    for _, w in ipairs(Work.list()) do check(w.key ~= "job", "and off the list") end
    local bars = part(top(), function(w) return w.works end)
    for i, w in ipairs(bars.works) do if w.key == "bend" then bars:onTap(nil, { pos = Geom:new{ x = bars.dimen.x + 5, y = bars.dimen.y + (i - 0.5) * bars.dimen.h / (#bars.works + (bars.more > 0 and 1 or 0)) } }) end end
    check(find(top(), "Stop it") and not find(top(), "since -"), "a work opens")
    shot("work")
    find(top(), "Stop it").callback()
    check(STOPPED, "and can be stopped")
    log(n .. " checks, " .. failed .. " failed")
    UIManager:quit(failed == 0 and 0 or 1)
end)
local function go()
    local s = table.remove(steps, 1)
    if not s then return end
    UIManager:scheduleIn(s[1], function()
        local ok, err = xpcall(s[2], debug.traceback)
        if not ok then log("FAIL", err) UIManager:quit(1) return end
        go()
    end)
end
go()
