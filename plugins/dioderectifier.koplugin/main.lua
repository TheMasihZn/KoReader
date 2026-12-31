-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Diode rectifier: the screen of apps/kos/dioderectifier.lua, which is translated from
translations/diodeRectifier/diodeRectifier.m. The fields come from DiodeRectifier.PARAMS.
]]
local DiodeRectifier = require("apps/kos/dioderectifier")
local LatexArt = require("apps/kos/latexart")
local Mat = require("apps/kos/mat")
local SimWindow = require("apps/kos/simwindow")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "dioderectifier", is_doc_only = false }

local SWEEP = 5 -- seconds in which Play draws the curves
local values = DiodeRectifier.defaults()

local function make()
    local r = DiodeRectifier.run(values)
    return { r = r, shown = #r.t, summary = DiodeRectifier.summary(r, values) }
end

local function advance(sim, dt)
    local n = #sim.r.t
    sim.at = sim.shown >= n and 1 or math.min(n, math.max(sim.at or 1, sim.shown) + n * dt / SWEEP)
    sim.shown = math.floor(sim.at)
end

--- Two plots above each other: voltages (y 0.5 to 1) and current (y 0 to 0.42).
local function scene(sim)
    local r = sim.r
    local S = LatexArt.scene{ xmin = -0.03, xmax = 1.03, ymin = -0.06, ymax = 1.08 }
    local top = Mat.max{ Mat.max(r.vin), Mat.max(r.vout) }
    local bottom = Mat.min{ Mat.min(r.vin), Mat.min(r.vout) }
    local peak = Mat.max{ Mat.max(r.id), 1e-15 }
    local function curve(series, low, high, y0, height, style)
        local points = {}
        for k = 1, sim.shown do
            points[k] = { r.t[k] / r.t[#r.t], y0 + (series[k] - low) / (high - low) * height }
        end
        if #points > 1 then S:path(points, style) end
    end
    S:line(0, 0.5 - bottom / (top - bottom) * 0.5, 1, 0.5 - bottom / (top - bottom) * 0.5, { gray = 0.7 })
    S:line(0, 0, 1, 0, { gray = 0.7 })
    curve(r.vin, bottom, top, 0.5, 0.5, { gray = 0.6, width = 2 })
    curve(r.vout, bottom, top, 0.5, 0.5, { width = 4 })
    curve(r.id, 0, peak, 0, 0.36, { width = 3 })
    S:text(0.5, 1.05, ("%.4g V"):format(top))
    S:text(0.5, 0.42, ("%.4g mA"):format(peak * 1e3))
    S:text(0.5, -0.035, ("%.4g ms"):format(r.t[#r.t] * 1e3))
    return S
end

-- three decimals, and no "-0.000"
local function number(x) return (("%.3f"):format(x):gsub("^%-(0%.000)$", "%1")) end

local function formulas(sim)
    local k, s = sim.shown, sim.summary
    return {
        ("%.3f ms: in %s V, out %s V, diode %s mA"):format(sim.r.t[k] * 1e3,
            number(sim.r.vin[k]), number(sim.r.vout[k]), number(sim.r.id[k] * 1e3)),
        ("last cycle: mean %.4f V, ripple %.4f V"):format(s.mean, s.ripple),
        ("peak current %.2f mA"):format(s.peak * 1e3),
    }
end

-- the shared controls take every value of the MATLAB file: whole numbers on a ruler, the others on a line without an end
local params = {}
for i, def in ipairs(DiodeRectifier.PARAMS) do
    local start = values[def.id]
    params[i] = { key = def.id, name = _(def.title), unit = def.unit ~= "" and def.unit or nil, min = def.min, max = def.max }
    if def.whole then
        params[i].step = 1
    else
        params[i].open, params[i].from, params[i].to = true, math.max(def.min, start / 30), math.min(def.max, start * 30)
    end
end

function App:launchApp()
    SimWindow.open{
        id = "dioderectifier",
        title = _("Diode rectifier"), make = make, advance = advance, scene = scene, formulas = formulas,
        params = params, values = values, changed = function() return make() end,
        keep = function(sim) return { shown = sim.shown, at = sim.at } end, -- the curves follow from the settings
        again = function(sim, data) sim.shown = math.max(1, math.min(#sim.r.t, math.floor(data.shown))) sim.at = tonumber(data.at) end,
        export = function(sim) return LatexArt.tikz(scene(sim)) end, paper = 8,
    }
end

return App
