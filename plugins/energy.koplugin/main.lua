-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Energy: a phone on a charger, and where each joule goes (apps/kos/energy.lua). The screen is that of all simulations.
"Measure" looks at the phone's own battery, and a second time when it is pressed again.
]]
local Energy = require("apps/kos/energy")
local LatexArt = require("apps/kos/latexart")
local SimWindow = require("apps/kos/simwindow")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "energy", is_doc_only = false }

local HOW = { wireless = _("Wireless"), shifted = _("Wireless, badly placed"), cable = _("Cable"), own = _("My own value") }
local cfg = { how = HOW.wireless, share = 54, wall_w = 12, mah = 5000, from = 20, work_w = 0, idle = 1, idle_w = 0.2, price = 0.3 }
local SETTING = "energy_measure" -- { first look, last result }

local function make()
    local share = cfg.share / 100
    for id, name in pairs(HOW) do if name == cfg.how then share = Energy.SHARES[id] or share end end
    return Energy.new{ share = share, wall_w = cfg.wall_w, mah = cfg.mah, from = cfg.from / 100, work_w = cfg.work_w, idle = cfg.idle, idle_w = cfg.idle_w }
end

local function wh(joules) return ("%.2f Wh"):format(joules / Energy.WH) end

local function scene(e)
    local a = e:account()
    local S = LatexArt.scene{ xmin = 0, xmax = 5, ymin = -0.2, ymax = 1.2 }
    local top = math.max(a.wall, 1)
    local bars = { { _("wall"), a.wall, 0.35 }, { _("battery"), a.stored, 0.6 }, { _("room"), a.room, 0.72 }, { _("outside"), a.outside, 0.82 } }
    for i, bar in ipairs(bars) do
        local high = math.max(0, bar[2]) / top
        S:rect(i - 0.36, 0, 0.72, high, { fill = true, gray = bar[3] })
        S:text(i, -0.1, bar[1])
        S:text(i, high + 0.07, ("%.2f"):format(bar[2] / Energy.WH)) -- without the unit: a narrow page has no room for it four times
    end
    S:text(0.25, 1.15, "Wh")
    S:line(0.4, 0, 4.6, 0, { gray = 0.35 })
    return S
end

local function measured()
    local kept = G_reader_settings:readSetting(SETTING) or {}
    if kept.first then return T(_("Measuring since %1. Press Measure again to end."), os.date("%H:%M", kept.first.at)) end
    local r = kept.last
    if not r then return end
    if r.seconds < 60 or r.joules == 0 then return _("Measured: too short, the battery counts in coarse steps") end
    local line = T(_("Measured on this phone: %1 in %2 min, %3 W"), wh(r.joules), math.floor(r.seconds / 60 + 0.5), ("%+.2f"):format(r.watts))
    if r.watts > 0 and r.plugged ~= "changed" then -- the wall is what masih reads from a power meter and enters
        line = line .. T(_(", %1 % of the wall's %2 W"), ("%.0f"):format(100 * r.watts / cfg.wall_w), cfg.wall_w)
    end
    return line
end

local function formulas(e)
    local a = e:account()
    local lines = {
        ("%d:%02d h, "):format(math.floor(e.t / 3600), math.floor(e.t / 60) % 60) .. T(_("battery %1 %"), math.floor(100 * e.battery / e.capacity + 0.5)),
        T(_("from the wall %1 = %2 kJ = %3 cent"), wh(a.wall), ("%.1f"):format(a.wall / 1000), ("%.2f"):format(100 * Energy.euros(a.wall, cfg.price))),
        T(_("heat: charging %1, waiting chargers %2, work %3"), wh(a.lost), wh(a.waiting), wh(a.work)),
        T(_("lost in charging %1 %; judged by time alone %2 %"), ("%.0f"):format(100 * a.loss), ("%.0f"):format(100 * a.by_time)),
        T(_("not explained: %1 J"), ("%.3f"):format(math.abs(a.open) < 5e-4 and 0 or a.open)),
        T(_("erasing 1 GB costs at least %1 J (Landauer)"), ("%.0e"):format(8e9 * Energy.BIT)),
        _("The settings are assumed until you enter measured ones."),
    }
    local answer = measured()
    if answer then table.insert(lines, 1, answer) end -- what was asked for last comes first: a low window ends before the last line
    return lines
end

local params = {
    { key = "how", name = _("Charger"), options = { HOW.wireless, HOW.shifted, HOW.cable, HOW.own } },
    { key = "share", name = _("Own value: reaches the battery"), unit = "%", min = 5, max = 100, step = 1 },
    { key = "wall_w", name = _("Power from the wall"), unit = "W", min = 1, max = 100, step = 0.5 },
    { key = "mah", name = _("Battery"), unit = "mAh", min = 500, max = 12000, step = 100 },
    { key = "from", name = _("Battery at the start"), unit = "%", min = 0, max = 100, step = 1 },
    { key = "work_w", name = _("Work done meanwhile"), unit = "W", min = 0, max = 15, step = 0.1 },
    { key = "idle", name = _("Chargers that only wait"), min = 0, max = 30, step = 1 },
    { key = "idle_w", name = _("Each of them takes"), unit = "W", min = 0, max = 3, step = 0.05 },
    { key = "price", name = _("Price of a kWh"), unit = "€", min = 0, max = 2, step = 0.01 },
}

local function measure(e, set, stop)
    stop()
    local now = Energy.battery()
    if not now then
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ text = _("This device does not say how much is in its battery.") })
        return
    end
    local kept = G_reader_settings:readSetting(SETTING) or {}
    if kept.first then kept = { last = Energy.between(kept.first, now) } else kept = { first = now, last = kept.last } end
    G_reader_settings:saveSetting(SETTING, kept)
    set(e)
end

function App:init() self.ui.menu:registerToMainMenu(self) end

function App:addToMainMenu(menu_items)
    menu_items.energy = { text = _("Energy"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

function App:launchApp()
    SimWindow.open{
        id = "energy",
        title = _("Energy"),
        make = make, advance = function(e, dt) -- 25 minutes in a second, in steps of a minute at most
            local seconds = 1500 * dt
            for _i = 1, math.ceil(seconds / 60) do e:advance(seconds / math.ceil(seconds / 60)) end
        end,
        step = function(e, frame) local want = e.t + 60 - 1e-6 repeat frame() until e.t >= want end,
        scene = scene, formulas = formulas, params = params, values = cfg,
        changed = function(_e, key) if key ~= "price" then return make() end end,
        export = function(e) return LatexArt.tikz(scene(e)) end,
        actions = { { text = _("Measure"), means = false, callback = measure } },
        paper = 5,
    }
end

return App
