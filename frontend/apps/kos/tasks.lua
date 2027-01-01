-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What runs in UniOS, how much of the phone's processing it uses, and how much it may use (functions/taskLimits.function).

    Tasks.list()              -- { { key =, kind =, title =, running =, state =, share =, memory =, limit =, … }, … }; state: see Tasks.stateOf
    Tasks.setLimit(key, 40)   -- at most 40 % of the phone's processing; 100 takes the limit away
    Tasks.stop(task)          -- ends its processes
    Tasks.ensure()            -- the limits hold: starts, renews or ends the small process that keeps them (tasklimit.sh)

Kinds: model (an engine with a model file), program (a Linux program with all it started, IntelliJ too), part (a process of
UniOS's own Android screens), other. Android shows an app only its own processes, so other apps are not here.
100 % = all cores of the phone. The part up to parse/rules is plain Lua without files: tests/kos/taskstest.lua.
]]

local Tasks = {}

Tasks.MIN = 5 -- percent; a model gets nowhere with less
local SETTING = "task_limits"
local ENGINES = { ["libllamaserver.so"] = true, ["libwhispercli.so"] = true }
local ORDER = { model = 1, program = 2, part = 3, other = 4 }

---------------------------------------------------------------- pure

local function base(path) return (path or ""):match("([^/]*)$") end

--- A line of /proc/<pid>/stat: the name may have spaces and brackets in it.
function Tasks.parse(stat)
    local pid, name, rest = (stat or ""):match("^(%d+) %((.*)%) (.*)$")
    if not pid then return nil end
    local f = {}
    for w in rest:gmatch("%S+") do f[#f + 1] = w end
    return { pid = tonumber(pid), name = name, state = f[1], ppid = tonumber(f[2]), ticks = tonumber(f[12]) + tonumber(f[13]), pages = tonumber(f[22]) }
end

--- What a process is by itself: { key, kind, title, text }, or nil when it belongs to what started it. `package` is UniOS's name in Android.
-- `text` is what tasklimit.sh looks for in the command line, a space around every word.
function Tasks.identify(args, package)
    local first = base(args[1])
    if ENGINES[first] then
        for i = 2, #args - 1 do
            if args[i] == "-m" then
                local file = base(args[i + 1])
                return { key = "model:" .. file, kind = "model", title = Tasks.modelTitle(file), text = "/" .. file .. " " }
            end
        end
    elseif first == "libproot.so" then
        for i = 2, #args do
            local tree = args[i]:match("([^/]+):/unios/app$")
            if tree then return { key = "program:" .. tree, kind = "program", title = tree, text = "/" .. tree .. ":/unios/app " } end
            if args[i] == "/opt/apkintellij/start.sh" then
                return { key = "program:IntelliJ", kind = "program", title = "IntelliJ", text = " /opt/apkintellij/start.sh " }
            elseif args[i] == "/opt/unios/display.sh" then
                return { key = "program:windows", kind = "program", title = "Windows of Linux programs", text = " /opt/unios/display.sh " }
            end
        end
    end
    if package and (args[1] == package or args[1]:sub(1, #package + 1) == package .. ":") then
        local part = args[1]:sub(#package + 2)
        return { key = "part:" .. part, kind = "part", title = part, text = " " .. args[1] .. " ", screen = part == "" or part == "reader" }
    end
end

--- "/x/gemma-3-1b-it-Q4_K_M.gguf" → "gemma-3-1b-it-Q4_K_M"
function Tasks.modelTitle(file) return (base(file):gsub("%.%w+$", "")) end

--- Processes { pid, ppid, ticks, pages, state, args } → tasks by key: { key, kind, title, text, pids, ticks, pages, asleep }.
function Tasks.group(processes, package)
    local by, own, tasks = {}, {}, {}
    for _, p in ipairs(processes) do by[p.pid] = p end
    for _, p in ipairs(processes) do own[p.pid] = Tasks.identify(p.args, package) end
    for _, p in ipairs(processes) do
        local id, q, steps = own[p.pid], p, 0
        while not id and by[q.ppid] and steps < 40 do
            q, steps = by[q.ppid], steps + 1
            local above = own[q.pid]
            if above then
                if above.kind == "program" then id = above end
                break
            end
        end
        if not id then -- the topmost one that is not a part of UniOS gives the name
            local top = p
            for _ = 1, 40 do
                local up = by[top.ppid]
                if not up or own[up.pid] then break end
                top = up
            end
            local name = base(top.args[1])
            id = { key = "other:" .. name, kind = "other", title = name, text = " " .. top.args[1] .. " " }
        end
        local t = tasks[id.key]
        if not t then
            t = { key = id.key, kind = id.kind, title = id.title, text = id.text, screen = id.screen, pids = {}, used = {}, pages = 0, asleep = true }
            tasks[id.key] = t
        end
        t.pids[#t.pids + 1], t.used[p.pid], t.pages = p.pid, p.ticks, t.pages + p.pages
        if p.state ~= "T" then t.asleep = false end
        if p.state == "D" then t.storage = true end
    end
    return tasks
end

--- Percent of all cores that a task used between two looks: ticks by process, hundredths of a second, `seconds` apart.
-- A process that is new since then counts with all it has done.
function Tasks.share(before, now, seconds, cores)
    local ticks = 0
    for pid, n in pairs(now) do ticks = ticks + math.max(0, n - (before[pid] or 0)) end
    return math.min(100, seconds > 0 and ticks / seconds / cores or 0)
end

Tasks.BUSY = 0.5 -- percent: what uses less is waiting

--- What a task is doing: off, asleep (stopped), calculating, loading (it waits for the storage), waiting, or nil before the second look.
function Tasks.stateOf(t)
    if not t.running then return "off" end
    if t.asleep then return "asleep" end
    if t.share and t.share >= Tasks.BUSY then return "calculating" end
    if t.storage then return "loading" end
    return t.share and "waiting" or nil
end

--- The limits that a task can have: { min =, step = }. Only engines are held by time; the others get whole cores.
function Tasks.steps(kind, cores, screen)
    if kind == "model" then return { min = Tasks.MIN, step = 5 } end
    local one = 100 / cores
    return { min = screen and math.min(100, 2 * one) or one, step = one }
end

--- The next possible limit for a wish in percent.
function Tasks.fit(percent, kind, cores, screen)
    local s = Tasks.steps(kind, cores, screen)
    local v = kind == "model" and percent or math.floor(percent / s.step + 0.5) * s.step
    return math.min(100, math.max(s.min, v))
end

--- The text for tasklimit.sh. limits: { [key] = { percent =, kind =, text =, screen = } }; order: the cores, the slowest first.
function Tasks.rules(limits, order)
    local keys, out, n = {}, {}, #order
    for key, l in pairs(limits) do if l.percent < 100 and not l.text:find("[\t\r\n]") then keys[#keys + 1] = key end end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local l = limits[key]
        local percent = Tasks.fit(l.percent, l.kind, n, l.screen)
        local count, mask = math.max(1, math.floor(percent * n / 100 + 0.5)), 0
        for i = 1, count do mask = mask + 2 ^ order[l.screen and n + 1 - i or i] end -- what is limited leaves the fast cores to the screen
        local how = l.kind == "model" and "slice" or l.kind == "part" and "own" or "tree"
        if how == "slice" or count < n then
            out[#out + 1] = ("%s\t%d\t%x\t%s\n"):format(how, math.floor(percent * n * 10 + 0.5), mask, l.text)
        end
    end
    return table.concat(out)
end

--- Models first, then programs, parts and the rest; in each what runs and uses most.
function Tasks.sort(list)
    table.sort(list, function(a, b)
        if a.kind ~= b.kind then return ORDER[a.kind] < ORDER[b.kind] end
        if a.running ~= b.running then return a.running end
        if math.floor((a.share or 0) + 0.5) ~= math.floor((b.share or 0) + 0.5) then return (a.share or 0) > (b.share or 0) end
        return a.title:lower() < b.title:lower()
    end)
    return list
end

---------------------------------------------------------------- the device

--- Replaceable for tests: { folder =, shell =, package =, models = { folder, … }, processes = fn }
Tasks._device = nil

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function device()
    if Tasks._device then return Tasks._device end
    local ok, android = pcall(require, "android")
    local d = { shell = "sh", models = {} }
    if ok and type(android) == "table" and android.dir then
        local home = android.dir:gsub("/files/?$", "")
        d.shell, d.folder = "/system/bin/sh", home .. "/cache/tasks"
        d.package = (read("/proc/self/cmdline") or ""):match("^([%w_%.]+)")
        d.models = { home .. "/no_backup", "/sdcard/Q/.q/models" }
    else
        d.folder = require("datastorage"):getDataDir() .. "/cache/tasks"
    end
    require("apps/kos/work").folder = d.folder .. "/work"
    Tasks._device = d
    return d
end

local cores -- { numbers of the cores, the slowest first }
function Tasks.cores()
    if cores then return cores end
    local speed = {}
    cores = {}
    while true do
        local n = #cores
        local lfs = require("libs/libkoreader-lfs")
        if n > 63 or not lfs.attributes("/sys/devices/system/cpu/cpu" .. n, "mode") then break end
        cores[n + 1] = n
        speed[n] = tonumber(read("/sys/devices/system/cpu/cpu" .. n .. "/cpufreq/cpuinfo_max_freq") or "") or 0
    end
    if #cores == 0 then cores = { 0 } speed[0] = 0 end
    table.sort(cores, function(a, b) if speed[a] ~= speed[b] then return speed[a] < speed[b] end return a < b end)
    return cores
end

local function processes()
    if device().processes then return device().processes() end
    local out = {}
    for name in require("libs/libkoreader-lfs").dir("/proc") do
        if name:match("^%d+$") then
            local p = Tasks.parse(read("/proc/" .. name .. "/stat"))
            local line = p and p.state ~= "Z" and read("/proc/" .. name .. "/cmdline")
            if line and line ~= "" then
                p.args = {}
                for w in line:gmatch("[^%z]+") do p.args[#p.args + 1] = w end
                -- not the process that keeps the limits
                if p.args[1] and not (p.args[2] or ""):find("tasklimit.sh", 1, true) then out[#out + 1] = p end
            end
        end
    end
    return out
end

--- Files of models on this phone that an engine for texts or speech can load.
local function modelFiles()
    local lfs = require("libs/libkoreader-lfs")
    local out = {}
    local function look(folder, depth)
        if lfs.attributes(folder, "mode") ~= "directory" then return end
        for name in lfs.dir(folder) do
            local path = folder .. "/" .. name
            if name ~= "." and name ~= ".." then
                local mode = lfs.attributes(path, "mode")
                if mode == "directory" then if depth > 0 then look(path, depth - 1) end
                elseif name:match("%.gguf$") or name:match("^ggml%-.*%.bin$") then out[#out + 1] = name end
            end
        end
    end
    for _, folder in ipairs(device().models or {}) do pcall(look, folder, 3) end
    return out
end

function Tasks.limits() return G_reader_settings:readSetting(SETTING) or {} end

local page
--- Bytes of a page of memory: 4096, or 16384 on newer phones. From the system's own files, as C is only for the kernel.
local function pageSize()
    if page then return page end
    local f = io.open("/proc/self/smaps", "rb")
    if f then
        for line in f:lines() do
            local kb = line:match("^KernelPageSize:%s*(%d+) kB")
            if kb then page = tonumber(kb) * 1024 break end
        end
        f:close()
    end
    page = page or 4096
    return page
end

local before, before_at
--- Everything that runs, every model of this phone, and everything with a limit.
function Tasks.list()
    local time = require("ui/time")
    local now, limits, n = time.now(), Tasks.limits(), #Tasks.cores()
    local tasks = Tasks.group(processes(), device().package)
    local seconds = before_at and time.to_s(now - before_at) or 0
    local seen, list = {}, {}
    for key, t in pairs(tasks) do
        t.running, t.memory = true, t.pages * pageSize()
        t.share = before and Tasks.share(before[key] or {}, t.used, seconds, n) or nil
        seen[key], list[#list + 1] = t.used, t
    end
    before, before_at = seen, now
    for _, file in ipairs(modelFiles()) do
        local key = "model:" .. file
        if not tasks[key] then
            tasks[key] = { key = key, kind = "model", title = Tasks.modelTitle(file), text = "/" .. file .. " " }
            list[#list + 1] = tasks[key]
        end
    end
    for key, l in pairs(limits) do
        if not tasks[key] then
            tasks[key] = { key = key, kind = l.kind, title = l.title, text = l.text, screen = l.screen }
            list[#list + 1] = tasks[key]
        end
    end
    for _, t in ipairs(list) do
        t.running = t.running or false
        t.state = Tasks.stateOf(t)
        t.limit = limits[t.key] and Tasks.fit(limits[t.key].percent, t.kind, n, t.screen) or 100
    end
    return Tasks.sort(list)
end

function Tasks.setLimit(task, percent)
    local limits = Tasks.limits()
    limits[task.key] = percent < 100 and { percent = percent, kind = task.kind, title = task.title, text = task.text, screen = task.screen } or nil
    G_reader_settings:saveSetting(SETTING, limits)
    Tasks.ensure()
end

local function signal(pid, number)
    local r = os.execute(("kill -%d %d 2>/dev/null"):format(number, pid))
    return r == 0 or r == true
end

--- Ends a task. One that sleeps or is held must be woken, or it would not notice.
function Tasks.stop(task)
    for _, pid in ipairs(task.pids or {}) do
        signal(pid, 15)
        signal(pid, 18)
    end
end

--- The process that keeps the limits, or nil.
local function keeper()
    local pid = tonumber(read(device().folder .. "/pid") or "")
    local line = pid and read("/proc/" .. pid .. "/cmdline")
    return line and line:find("tasklimit.sh", 1, true) and pid or nil
end

local checking
function Tasks.ensure()
    local folder = device().folder
    local rules, running = Tasks.rules(Tasks.limits(), Tasks.cores()), keeper()
    if rules ~= "" or running then
        if not running or read(folder .. "/rules") ~= rules then
            if running then signal(running, 15) end -- it lets go of everything first
            require("util").makePath(folder)
            local f = io.open(folder .. "/rules", "wb")
            if not f then return false end
            f:write(rules)
            f:close()
            if rules ~= "" then
                local script = require("libs/libkoreader-lfs").currentdir() .. "/frontend/apps/kos/tasklimit.sh"
                os.execute(("%s '%s' '%s' '%s' </dev/null >/dev/null 2>&1 &"):format(device().shell, script, folder .. "/rules", folder))
            end
        end
    end
    -- Were it ended by Android just while it holds a model, the model would wait for ever.
    if not checking and rules ~= "" then
        checking = true
        require("ui/uimanager"):scheduleIn(30, function() checking = nil Tasks.ensure() end)
    end
    return true
end

return Tasks
