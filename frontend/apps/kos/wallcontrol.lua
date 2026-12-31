-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The controls of the phone and of UniOS as things on the endless table (masih, 2026-12-31: light and the like are items there too; no two in
one place, whole quanta between them, which the cells of apps/kos/ui/wallmap.lua give by themselves).

    WallControl.items()            { { control = id, name, file (its picture), state(), tap(done) | specs, state table … }, … }: the light, the
                                   sound, and the controls around the hand, and the switches of Quick settings in the user's order (plugins/quicktoggles.koplugin)
    WallControl.size(it, w)        the height its controls need in the width w
    WallControl.open(it, s)        fills the sheet of one with values (light, sound, speed of the voice): UniOS's own controls (ui/controls.lua)

A switch changes where it stands; one with values opens as a sheet. They belong to the device, so they run in the mother, never in a sandbox.
]]

local Device = require("device")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local Style = require("apps/kos/winstyle")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local WallControl = {}

local function file(name) return "resources/icons/mdlight/" .. name .. ".svg" end

local function light()
    local powerd = Device:hasFrontlight() and Device:getPowerDevice()
    if not powerd then return end
    local lo, hi = powerd.fl_min or 0, powerd.fl_max or 100
    local specs = { { key = "light", name = _("Light"), min = lo, max = hi, step = 1 } }
    if Device:hasNaturalLight() then specs[2] = { key = "warmth", name = _("Warmth"), min = 0, max = 100, step = 1 } end
    return { control = "light", name = _("Light"), file = file("kos.qs.light"), specs = specs,
        read = function() return { light = powerd:frontlightIntensity(), warmth = specs[2] and powerd:frontlightWarmth() or nil } end,
        write = function(key, v) if key == "light" then powerd:setIntensity(math.floor(v + 0.5)) else powerd:setWarmth(math.floor(v + 0.5)) end end }
end

local function sound()
    local Apps = require("apps/kos/androidapps")
    local now, most = Apps.volume()
    if not now then return end
    return { control = "sound", name = _("Sound"), file = file("kos.qs.voice"), specs = { { key = "sound", name = _("Sound"), min = 0, max = most, step = 1 } },
        read = function() return { sound = Apps.volume() or now } end, write = function(_key, v) Apps.volume(math.floor(v + 0.5)) end }
end

-- The controls around the hand (apps/kos/focusring.lua) that are neither a program nor a switch of their own.
local AROUND = { speak = true, keyboard = true, search = true, hand = true, power = true }
local function around(out)
    for _i, one in ipairs(require("apps/kos/focusring").items("over")) do
        if AROUND[one.id] then
            out[#out + 1] = { control = one.id, name = one.text, icon = one.icon, state = function() return one.on end, again = true,
                tap = function(done) one.tap() done() end, hold = one.hold }
        end
    end
end

local function switches(out)
    local plugin = require("pluginloader"):getPluginInstance("quicktoggles")
    local quick = plugin and plugin:switches()
    local QuickTiles = require("apps/kos/quicktiles")
    for _i, tile in ipairs(quick and quick.tiles or {}) do
        if tile.id ~= "frontlight" then
            local it = { control = "tile." .. tile.id, name = _(tile.title), file = tile.icon_file or file(tile.icon or "kos.qs.plugin"), hold = function() quick.hold(tile) end }
            if tile.kind == "slider" then
                it.specs = { { key = tile.key, name = it.name, unit = tile.unit, min = tile.min, max = tile.max, step = tile.step } }
                it.read = function() return { [tile.key] = QuickTiles.snap(tile, quick.ctx.read(tile.key)) } end
                it.write = function(_key, v) QuickTiles.slide(tile, quick.ctx, (v - tile.min) / (tile.max - tile.min)) end
            else
                it.state = function() return QuickTiles.state(tile, quick.ctx).active end
                it.tap = function(done) quick.tap(tile, done) end
            end
            out[#out + 1] = it
        end
    end
end

function WallControl.items()
    local out = {}
    for _i, one in ipairs{ light, sound, around, switches } do
        local ok, it = pcall(one, out)
        if not ok then logger.warn("WallControl:", it) elseif it then out[#out + 1] = it end
    end
    return out
end

local function panel(it, w, h, parent)
    return require("apps/kos/ui/controls").new{ width = w, height = h, specs = it.specs, state = it.read(), changed = it.write, show_parent = parent }
end

function WallControl.size(it, w)
    local one = panel(it, w)
    local h = one.full or one:getSize().h
    one:free()
    return h
end

local Page = InputContainer:extend{ covers_fullscreen = true }
function Page:init() self[1] = panel(self.it, self.dimen.w, self.dimen.h, self) end
function Page:paintTo(bb, x, y)
    local p = Style.painter(bb, x, y)
    p:rect(0, 0, self.dimen.w, self.dimen.h, p.c.card)
    self[1]:paintTo(bb, x, y + math.floor((self.dimen.h - self[1]:getSize().h) / 2))
end

function WallControl.open(it, s)
    local Scaling = require("apps/kos/scaling")
    s.parts = { { Scaling, "popupAutoscaleEnabled", value = function() return false end } } -- a small sheet, but not a small window: letters as everywhere
    s:run(function() UIManager:show(Page:new{ it = it, dimen = Geom:new{ x = 0, y = 0, w = s.w, h = s.h } }) end)
end

return WallControl
