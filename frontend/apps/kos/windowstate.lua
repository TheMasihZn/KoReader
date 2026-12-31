-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Where each program's window was when it was last moved, sized or closed.

It is kept twice. The settings (kos_place_<app id>) answer at once. The state log Q/.q/state/windows/<device>.jsonl
(apps/kos/qstate.lua) holds every change, append-only, as `window.<app id>.activeFrame`:

    { place = "float", x =, y =, width =, height = (shares of the free area, so it fits any screen), max =, opacity =,
      fit = (as high as its content) }

A device whose settings know nothing of a program asks the log, so the window comes back as it was on the other one.
]]

local WindowState = {}

local store -- the open log, false when Q or its instance is not known

--- Pure: settings record ↔ log record.
function WindowState.toFrame(p)
    local s = p.shares or {}
    return { place = p.place, x = s.x, y = s.y, width = s.w, height = s.h, max = p.max, opacity = p.opacity, fit = p.fit }
end
function WindowState.fromFrame(f)
    if type(f) ~= "table" or type(f.place) ~= "string" then return nil end
    local shares = f.x and f.y and f.width and f.height and { x = f.x, y = f.y, w = f.width, h = f.height } or nil
    return { place = f.place, shares = shares, max = f.max, opacity = f.opacity, fit = f.fit }
end

local function log()
    if store ~= nil then return store end
    store = false
    -- Q's folder and this device's name in it: the QUI plugin knows them.
    local qui = (require("pluginloader").loaded_plugins or {}).qui
    local found, root, instance = pcall(function() return qui:place() end)
    if not (found and root and instance and require("libs/libkoreader-lfs").attributes(root, "mode") == "directory") then
        store = nil -- Q may be set up later
        return
    end
    local lfs, util = require("libs/libkoreader-lfs"), require("util")
    local fs = {
        mkdir = function(p) return util.makePath(p) end,
        size = function(p) return lfs.attributes(p, "size") end,
        read = function(p, from)
            local f = io.open(p, "rb")
            if not f then return "" end
            f:seek("set", from or 0)
            local s = f:read("*a") or ""
            f:close()
            return s
        end,
        append = function(p, s)
            local f = assert(io.open(p, "ab"))
            f:write(s)
            f:close()
        end,
        list = function(d)
            local out = {}
            if lfs.attributes(d, "mode") == "directory" then for f in lfs.dir(d) do out[#out + 1] = f end end
            return out
        end,
    }
    local ok, s = pcall(function()
        return require("apps/kos/qstate").open(fs, { dir = root .. "/.q/state/windows", instance = instance,
            clock = function() return os.time() * 1000 end })
    end)
    if ok then store = s else require("logger").warn("WindowState:", s) end
    return store
end

local function path(app_id) return "window." .. app_id .. ".activeFrame" end

--- { place, shares, max, opacity } or nil when the program has never been open.
function WindowState.get(app_id)
    local saved = G_reader_settings:readSetting("kos_place_" .. app_id)
    if type(saved) == "table" then return saved end
    local s = log()
    return s and WindowState.fromFrame(s:get(path(app_id))) or nil
end

function WindowState.set(app_id, p)
    G_reader_settings:saveSetting("kos_place_" .. app_id, p)
    local Corridor = package.loaded["apps/kos/corridor"]
    if Corridor and Corridor.current() then return end -- the log is about the device's own windows
    local s = log()
    if not s then return end
    local ok, err = pcall(s.commit, s, { { op = "set", path = path(app_id), new = WindowState.toFrame(p) } })
    if not ok then require("logger").warn("WindowState:", err) end
end

return WindowState
