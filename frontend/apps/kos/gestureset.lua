-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One default set of edge gestures (`apps/kos/gestureset.lua`), applied to every surface that is placed on screen:
the file browser and reader (through the Gestures plugin's defaults), every full-screen app window and every pane of
the split view, each measured against its own edges, not the screen's.

    left edge up / down     brighter / dimmer (frontlight)
    right edge up / down    warmer / cooler (natural light)
    top / bottom edges      free

The data lives in `Q/gestures.json` (written from DEFAULT the first time, then yours to edit, and synced with Q).
Each surface (an app id, "reader", "filemanager", ...) gets a copy of the default; changing a gesture for one surface
(`setOverride`) stores only the difference, in the setting `kos_gesture_overrides`, and never touches the default.

Pure apart from `load`/`save` (file) and `run` (Dispatcher), so tools/corridor/gestureset_test.lua checks it.
]]

local GestureSet = {}

GestureSet.SETTINGS_KEY = "kos_gesture_overrides" -- { [surface] = { [gesture] = action table | false } }
GestureSet.FILE = "gestures.json"                 -- inside Q
GestureSet.EDGE_RATIO = 1 / 8                     -- the Gestures plugin's edge zone width

--- The one default. Gesture ids and action tables are the Gestures plugin's own, so the same entries feed it.
-- `needs`: only on devices with that light.
GestureSet.DEFAULT = {
    one_finger_swipe_left_edge_up = { action = { increase_frontlight = 0 }, needs = "frontlight" },
    one_finger_swipe_left_edge_down = { action = { decrease_frontlight = 0 }, needs = "frontlight" },
    one_finger_swipe_right_edge_up = { action = { increase_frontlight_warmth = 0 }, needs = "naturallight" },
    one_finger_swipe_right_edge_down = { action = { decrease_frontlight_warmth = 0 }, needs = "naturallight" },
    one_finger_swipe_top_edge_right = { action = false },
    one_finger_swipe_top_edge_left = { action = false },
    one_finger_swipe_bottom_edge_right = { action = false },
    one_finger_swipe_bottom_edge_left = { action = false },
}

local function copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copy(v) end
    return c
end

local function deviceHas(device, need)
    if not need then return true end
    if not device then return true end
    if need == "frontlight" then return device.hasFrontlight and device:hasFrontlight() or false end
    if need == "naturallight" then return device.hasNaturalLight and device:hasNaturalLight() or false end
    return true
end

local base -- the loaded default (from Q/gestures.json or DEFAULT)

--- The default set in use: { [gesture] = { action = table|false, needs = ... } }.
function GestureSet.base()
    return base or GestureSet.DEFAULT
end

--- Replaces the default in use (tests, or after editing Q/gestures.json).
function GestureSet.setBase(set)
    base = set
end

--- Reads `path` (JSON); writes DEFAULT there first when it does not exist. Keeps DEFAULT on any error.
-- io: optional { read = fn(path) -> text|nil, write = fn(path, text), decode = fn, encode = fn } for tests.
function GestureSet.load(path, io_)
    io_ = io_ or {}
    local read = io_.read or function(p)
        local f = io.open(p, "rb"); if not f then return nil end
        local s = f:read("*a"); f:close(); return s
    end
    local write = io_.write or function(p, s)
        local f = io.open(p, "wb"); if f then f:write(s); f:close() end
    end
    local decode = io_.decode or function(s) return require("json").decode(s) end
    local encode = io_.encode or function(t)
        local s = require("json").encode(t)
        return require("apps/kos/jsonpretty").pretty(s, { sort_keys = true }) or s
    end
    local text = read(path)
    if not text then
        pcall(function() write(path, encode({ gestures = GestureSet.DEFAULT })) end)
        base = nil
        return GestureSet.DEFAULT
    end
    local ok, data = pcall(decode, text)
    if ok and type(data) == "table" and type(data.gestures) == "table" then
        local set = {}
        for id, entry in pairs(data.gestures) do
            if type(id) == "string" and type(entry) == "table" then
                set[id] = { action = entry.action or false, needs = entry.needs }
            end
        end
        base = set
        return set
    end
    base = nil
    return GestureSet.DEFAULT
end

--- The Gestures plugin's form: { [gesture] = action table } for what this device has (for its defaults.lua).
function GestureSet.pluginDefaults(device)
    local out = {}
    for id, entry in pairs(GestureSet.base()) do
        if entry.action and deviceHas(device, entry.needs) then out[id] = copy(entry.action) end
    end
    return out
end

--- The set for one placed surface: a copy of the default with that surface's own changes on top.
-- overrides: the whole kos_gesture_overrides table (optional).
function GestureSet.forSurface(surface, overrides, device)
    local set = {}
    for id, entry in pairs(GestureSet.base()) do
        if deviceHas(device, entry.needs) then set[id] = copy(entry.action) end
    end
    local own = overrides and surface and overrides[surface]
    if type(own) == "table" then
        for id, action in pairs(own) do set[id] = copy(action) end
    end
    return set
end

--- Changes one gesture for one surface only (action false = nothing). Returns the new overrides table.
function GestureSet.setOverride(overrides, surface, gesture, action)
    overrides = overrides or {}
    overrides[surface] = overrides[surface] or {}
    overrides[surface][gesture] = action == nil and false or copy(action)
    return overrides
end

--- Drops a surface's own changes (back to the default).
function GestureSet.reset(overrides, surface)
    if overrides then overrides[surface] = nil end
    return overrides
end

--- Which edge gesture a swipe is, measured against `rect` ({x, y, w, h}); nil when it does not start on an edge.
-- ges: { ges = "swipe", pos = {x, y}, direction = "north"|"south"|"east"|"west" }
function GestureSet.edgeGesture(ges, rect, ratio)
    if not (ges and ges.ges == "swipe" and ges.pos and rect) then return nil end
    ratio = ratio or GestureSet.EDGE_RATIO
    local x, y = ges.pos.x - rect.x, ges.pos.y - rect.y
    if x < 0 or y < 0 or x > rect.w or y > rect.h then return nil end
    local dir = ges.direction
    local ew, eh = rect.w * ratio, rect.h * ratio
    if x <= ew and (dir == "north" or dir == "south") then
        return dir == "north" and "one_finger_swipe_left_edge_up" or "one_finger_swipe_left_edge_down"
    end
    if x >= rect.w - ew and (dir == "north" or dir == "south") then
        return dir == "north" and "one_finger_swipe_right_edge_up" or "one_finger_swipe_right_edge_down"
    end
    if y <= eh and (dir == "east" or dir == "west") then
        return dir == "east" and "one_finger_swipe_top_edge_right" or "one_finger_swipe_top_edge_left"
    end
    if y >= rect.h - eh and (dir == "east" or dir == "west") then
        return dir == "east" and "one_finger_swipe_bottom_edge_right" or "one_finger_swipe_bottom_edge_left"
    end
    return nil
end

--- The action for a swipe on a surface, or nil. surface: id string; rect: the surface's own rectangle.
function GestureSet.actionFor(ges, rect, surface, overrides, device)
    local id = GestureSet.edgeGesture(ges, rect)
    if not id then return nil end
    local action = GestureSet.forSurface(surface, overrides, device)[id]
    if type(action) == "table" and next(action) ~= nil then return action, id end
    return nil
end

local loaded = false

--- On device: reads Q/gestures.json once (q_root setting, default /sdcard/Q).
function GestureSet.ensureLoaded()
    if loaded then return end
    loaded = true
    local root = require("apps/kos/qfractal").here()
    pcall(GestureSet.load, root .. "/" .. GestureSet.FILE)
end

--- Runs the action for `ges` on the surface. Returns true if one ran.
function GestureSet.run(ges, rect, surface)
    if G_reader_settings and G_reader_settings:readSetting("kos_surface_gestures") == false then return false end
    GestureSet.ensureLoaded()
    local overrides = G_reader_settings and G_reader_settings:readSetting(GestureSet.SETTINGS_KEY) or nil
    local ok_dev, Device = pcall(require, "device")
    local action = GestureSet.actionFor(ges, rect, surface, overrides, ok_dev and Device or nil)
    if not action then return false end
    local Dispatcher = require("dispatcher")
    Dispatcher:execute(action, { gesture = ges })
    return true
end

return GestureSet
