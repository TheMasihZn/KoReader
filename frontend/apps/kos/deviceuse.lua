--[[--
What the device uses right now, for what, and against before: the rows at the top of the overview of the endless table
(masih, 2026-12-31 17:18). A tap opens the Task manager, where each model and program has its limit (apps/kos/tasks.lua).

    DeviceUse.look(wall)              measures: { { id, name, share (0 … 100), before, who }, … }; twice a second at most
    DeviceUse.paint(p, wall, W, h)    the row, one cell for each
    DeviceUse.space(wall)             pure: how much of the table holds something, now and as it was laid out before 17:15 (cells of 2 x 3 quanta,
                                      programs 0.78 of the page wide)

before = what was measured when the overview was opened the last time (setting kos_device_use), for the table: the earlier layout.
Processing counts only UniOS and what it started: Android shows an app no more than that. Memory and storage are the whole device's.
]]

local Style = require("apps/kos/winstyle")
local WallMap = require("apps/kos/ui/wallmap")
local _ = require("gettext")

local DeviceUse = {}

local function filled(o)
    local w = WallMap.wall(o)
    local n = 0
    for i = 1, o.count do if w:place(i) then n = n + 1 end end
    for _i, p in ipairs(w.sheets) do n = n + math.ceil(p.w / o.cw) * math.ceil(p.h / o.ch) * (p.part or 1) end
    return 100 * n / (w.cols * w.rows)
end

function DeviceUse.space(wall)
    local now, q, sheets, old = 0, Style.q(1), {}, {}
    local w = wall.wall
    for i = 1, #wall.items do if w:place(i) then now = now + 1 end end
    for _i, p in ipairs(w.sheets) do now = now + math.ceil(p.w / w.cw - 0.01) * math.ceil(p.h / w.ch - 0.01) end
    for i, p in ipairs(w.sheets) do
        sheets[i] = { id = i, c = 3 * i, r = 0, w = math.max(2, math.floor((wall.W > wall.H and 0.45 or 0.78) * wall.W / 2 / q)) * 2 * q, h = math.max(1, math.floor(0.72 * wall.H / 3 / q)) * 3 * q }
        local sheet = wall:sheet(p.id)
        local _it, at = wall:_item(sheet or {})
        if at then old[at] = true end
    end
    return 100 * now / (w.cols * w.rows), filled{ count = #wall.items, hide = old, cw = 2 * q, ch = 3 * q, W = wall.W, H = wall.H, sheets = sheets }
end

local function meminfo()
    local f = io.open("/proc/meminfo", "r")
    if not f then return end
    local text = f:read("*a")
    f:close()
    local all, free = tonumber(text:match("MemTotal:%s*(%d+)")), tonumber(text:match("MemAvailable:%s*(%d+)"))
    if all and free then return 100 * (all - free) / all, all * 1024 end
end

local seen -- { at, list }

local function measure()
    local out = {}
    local ok, tasks = pcall(function() return require("apps/kos/tasks").list() end)
    local cpu, busy, large, known
    for _i, t in ipairs(ok and tasks or {}) do
        if t.running then
            if t.share then known, cpu = true, (cpu or 0) + t.share if not busy or t.share > busy.share then busy = t end end
            if not large or t.memory > large.memory then large = t end
        end
    end
    local function name(t) return t and (t.title ~= "" and t.title or "UniOS") or nil end
    out[#out + 1] = { id = "cpu", name = _("Processing"), share = known and cpu or nil, who = busy and busy.share >= 0.5 and name(busy) }
    local used, all = meminfo()
    out[#out + 1] = { id = "memory", name = _("Memory"), share = used, who = large and all and ("%s %d %%"):format(name(large), math.floor(100 * large.memory / all + 0.5)) }
    local disk = require("util").diskUsage(require("datastorage"):getFullDataDir())
    if disk.total and disk.total > 0 then
        out[#out + 1] = { id = "storage", name = _("Storage"), share = 100 * disk.used / disk.total, who = ("%d GB %s"):format(math.floor((disk.available or 0) / 1e9), _("free")) }
    end
    local Device = require("device")
    if Device:hasBattery() then
        local fine, level = pcall(function() return Device:getPowerDevice():getCapacity() end)
        if fine and level then out[#out + 1] = { id = "battery", name = _("Battery"), share = tonumber(level) } end
    end
    return out
end

--- opened: the overview was not seen until now; what was measured last becomes "before".
function DeviceUse.look(wall, opened)
    local now = os.time()
    if opened then
        DeviceUse.before = G_reader_settings:readSetting("kos_device_use") or {}
        seen = nil
    end
    if not seen or now - seen.at >= 2 then
        local list, kept = measure(), {}
        for _i, o in ipairs(list) do kept[o.id] = o.share end
        seen = { at = now, list = list }
        G_reader_settings:saveSetting("kos_device_use", kept)
    end
    local out = {}
    local a, b = DeviceUse.space(wall)
    out[1] = { id = "space", name = _("Room"), share = a, before = b, who = ("%d %s"):format(#wall.wall.sheets, _("open")) }
    for _i, o in ipairs(seen.list) do
        out[#out + 1] = o
        o.before = (DeviceUse.before or {})[o.id]
    end
    return out
end

function DeviceUse.paint(p, wall, W, h)
    local c, list = p.c, wall.use or {}
    p:rect(0, 0, W, h, c.bar)
    local n = #list
    if n == 0 then return end
    local cell, pad, line = math.floor(W / n), Style.dp(3), math.floor(h / 4)
    local look = { size = 11, middle = line }
    while look.size > 7 and p:lineHeight(look) > line do look.size = look.size - 1 end
    for i, o in ipairs(list) do
        local x, w = (i - 1) * cell + pad, cell - 2 * pad
        local function text(row, t, colour) if t then p:text(t, x, row * line, w, colour, look) end end
        local share = o.share and ("%d %%"):format(math.floor(o.share + 0.5)) or "…"
        text(0, o.name, c.text2)
        text(1, share, c.text)
        text(2, o.before and ("%s %d %%"):format(_("before"), math.floor(o.before + 0.5)), c.text2)
        text(3, o.who, c.text2)
        -- how full it is, on the lower edge
        p:rect(x, h - math.max(1, Style.dp(2)), math.floor(w * math.min(100, o.share or 0) / 100), math.max(1, Style.dp(2)), c.accent)
    end
end

function DeviceUse.open()
    local Registry = require("apps/kos/appregistry")
    local app = Registry.app("tasks")
    if app then Registry:launch(app) end
end

return DeviceUse
