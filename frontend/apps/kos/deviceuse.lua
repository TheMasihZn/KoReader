-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What the device uses, in an opening of the endless table (masih, 2026-12-31 19:21: one graph with one x axis and one y axis, all resources in it over each
other; the programs lie on the surface of a black hole, and where that is empty one sees inside, where geodesics are the curves).

    DeviceUse.look(wall)              keeps a sample { at, space, cpu, memory, storage, battery } in % of all there is, at most one in two seconds,
                                      only when the overview is opened or touched; setting kos_device_use
    DeviceUse.past(now, R)            pure: { { x, id = share, … }, … } from the first to the last: x = -1 … 1, the time on a finite axis
    DeviceUse.disc(x, y)              pure: the square of the two axes on the round opening of radius 1
    DeviceUse.paint(p, spot, r, k, icon)  the opening; spot(u, v) = where its point u, v (-r … r) is seen
    DeviceUse.open()                  the Task manager, where each model and program has its limit (apps/kos/tasks.lua)

Time: x = 1 - 2 a / (a + A), a = how long ago, A = half of the samples are older. So all of the past fits in, and what is infinitely long ago lies on the
rim. The rim is both axes: below is 0 %, above 100 %, at the right now. A curve that never changes runs from rim to rim as a line of latitude.
Processing counts only UniOS and what it started: Android shows an app no more than that. Memory and storage are the whole device's.
]]

local Style = require("apps/kos/winstyle")

local DeviceUse = {}

--- How much of the table holds something, in %.
function DeviceUse.space(wall)
    local w, now = wall.wall, 0
    for i = 1, #wall.items do if w:place(i) then now = now + 1 end end
    for _i, p in ipairs(w.sheets) do if p.id ~= "hole" then now = now + math.ceil(p.w / w.cw - 0.01) * math.ceil(p.h / w.ch - 0.01) end end
    return 100 * now / (w.cols * w.rows)
end

local function meminfo()
    local f = io.open("/proc/meminfo", "r")
    if not f then return end
    local text = f:read("*a")
    f:close()
    local all, free = tonumber(text:match("MemTotal:%s*(%d+)")), tonumber(text:match("MemAvailable:%s*(%d+)"))
    if all and free then return 100 * (all - free) / all, all * 1024 end
end

local ORDER = { "space", "cpu", "memory", "storage", "battery" }

local function measure()
    local out = {}
    local ok, tasks = pcall(function() return require("apps/kos/tasks").list() end)
    for _i, t in ipairs(ok and tasks or {}) do if t.running and t.share then out.cpu = (out.cpu or 0) + t.share end end
    out.memory = meminfo()
    local disk = require("util").diskUsage(require("datastorage"):getFullDataDir())
    if disk.total and disk.total > 0 then out.storage = 100 * disk.used / disk.total end
    local Device = require("device")
    if Device:hasBattery() then
        local fine, level = pcall(function() return Device:getPowerDevice():getCapacity() end)
        if fine then out.battery = tonumber(level) end
    end
    return out
end

local list -- of samples, the last one is the newest

function DeviceUse.look(wall)
    if not list then
        list = G_reader_settings:readSetting("kos_device_use") or {}
        if not list[1] or not list[1].at then list = {} end
    end
    local now, last = os.time(), list[#list]
    if last and now < last.at then list, last = {}, nil end -- the clock was set back
    if not last or now - last.at >= 2 then
        last = measure()
        last.at = now
        list[#list + 1] = last
        -- what would lie on the same pixel of the opening is one sample
        local past, x = DeviceUse.past(now), nil
        for i = #list - 1, 2, -1 do
            if (x or 1) - past[i].x < 1 / wall.W then table.remove(list, i) else x = past[i].x end
        end
    end
    last.space = DeviceUse.space(wall)
    for _i, id in ipairs(ORDER) do if last[id] then last[id] = math.floor(10 * math.max(0, math.min(100, last[id])) + 0.5) / 10 end end
    G_reader_settings:saveSetting("kos_device_use", list)
    return list
end

function DeviceUse.past(now)
    local out = {}
    local half = math.max(1, now - (list[math.ceil(#list / 2)] or { at = now }).at)
    for i, o in ipairs(list) do
        local a = now - o.at
        out[i] = { x = 1 - 2 * a / (a + half), of = o }
    end
    return out
end

function DeviceUse.disc(x, y) return x * math.sqrt(1 - y * y / 2), y * math.sqrt(1 - x * x / 2) end

--- An unbroken line, w wide.
function DeviceUse.line(p, spots, w, colour)
    local x, y
    for _i, o in ipairs(spots) do
        if x then
            local n = math.max(1, math.ceil(math.max(math.abs(o[1] - x), math.abs(o[2] - y))))
            for i = 1, n do p:rect(math.floor(x + (o[1] - x) * i / n - w / 2 + 0.5), math.floor(y + (o[2] - y) * i / n - w / 2 + 0.5), w, w, colour) end
        end
        x, y = o[1], o[2]
    end
end

local line = DeviceUse.line

function DeviceUse.paint(p, spot, r, k, icon)
    local c, one = p.c, math.max(1, Style.dp(1))
    local function at(x, y) -- of the graph
        x, y = DeviceUse.disc(x, y)
        local a, b = spot(x * r, -y * r)
        return { a, b }
    end
    local rim = {}
    for i = 0, 72 do rim[#rim + 1] = { spot(r * math.cos(i * math.pi / 36), r * math.sin(i * math.pi / 36)) } end
    line(p, rim, one, c.pill)
    if not list or #list == 0 then return end
    if icon >= 6 then for i = -2, 2 do for j = -2, 2 do if i * j ~= 4 and i * j ~= -4 then local o = at(i / 2 * 0.98, j / 2 * 0.98) p:rect(math.floor(o[1]), math.floor(o[2]), one, one, c.stroke) end end end end
    local now, past, ends = os.time(), nil, {}
    past = DeviceUse.past(now)
    local last = {} -- of each the newest that is known: the use of the processor is the difference between two looks, the first look has none
    for _i, h in ipairs(past) do for id, n in pairs(h.of) do last[id] = n end end
    for _i, id in ipairs(ORDER) do if last[id] then ends[#ends + 1] = { id = id, y = last[id] / 50 - 1 } end end
    -- each curve ends in its icon; one thing in a place: where two shares are the same, their ends bend apart
    local gap = math.min(1.7 / math.max(1, #ends), 1.25 * icon / math.max(1, k * r))
    table.sort(ends, function(a, b) return a.y < b.y end)
    for i, o in ipairs(ends) do o.to = math.max(o.y, i > 1 and ends[i - 1].to + gap or -0.85) end
    local top = 0.85
    for i = #ends, 1, -1 do ends[i].to = math.min(ends[i].to, top) top = ends[i].to - gap end
    local FROM, TO = 0.45, 0.72 -- between them the ends bend, after them the icon stands
    for i, o in ipairs(ends) do
        local spots, x0, y0 = {}, nil, nil
        local colour = o.id == "cpu" and c.accent or i % 2 == 0 and c.text or c.text2
        local function add(x, y) -- a straight line of the graph is a curve here
            local n = x0 and math.max(1, math.ceil(16 * math.max(math.abs(x - x0), math.abs(y - y0)))) or 1
            for a = 1, n do
                local u, v = x0 and x0 + (x - x0) * a / n or x, y0 and y0 + (y - y0) * a / n or y
                local z = math.max(0, math.min(1, (u - FROM) / (TO - FROM)))
                z = z * z * (3 - 2 * z)
                if u <= TO + 1e-9 then spots[#spots + 1] = at(u, v + (o.to - v) * z) end
            end
            x0, y0 = x, y
        end
        for _j, h in ipairs(past) do if h.of[o.id] then
            if not x0 then add(-1, h.of[o.id] / 50 - 1) end -- before the first sample: as it was then
            add(h.x, h.of[o.id] / 50 - 1)
        end end
        add(1, y0)
        line(p, spots, one, colour)
        if icon >= 6 then
            local e = at(TO, o.to)
            local x, y, colour = math.floor(e[1] + 2 * one), math.floor(e[2] - icon / 2), o.id == "cpu" and c.accent or nil
            local app = ({ space = "windows", cpu = "tasks", memory = "modules" })[o.id]
            if app then Style.paintIcon(p.bb, (Style.appIcon(require("apps/kos/appregistry").app(app) or { id = app })), p.x + x, p.y + y, icon, colour)
            else p:icon(o.id == "storage" and "storage" or "battery" .. math.floor(last.battery / 10 + 0.5), x, y, icon) end
        end
    end
end

function DeviceUse.open()
    local Registry = require("apps/kos/appregistry")
    local app = Registry.app("tasks")
    if app then Registry:launch(app) end
end

return DeviceUse
