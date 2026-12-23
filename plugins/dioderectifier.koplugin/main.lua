--[[--
Diode rectifier: the screen of apps/kos/dioderectifier.lua, which is translated from
translations/diodeRectifier/diodeRectifier.m. The fields come from DiodeRectifier.PARAMS.
]]
local DiodeRectifier = require("apps/kos/dioderectifier")
local LatexArt = require("apps/kos/latexart")
local Mat = require("apps/kos/mat")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local SimWindow = require("apps/kos/simwindow")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "dioderectifier", is_doc_only = false }

local FRAMES = 40 -- Play draws the curves in this many steps
local values = DiodeRectifier.defaults()

local function make()
    local r = DiodeRectifier.run(values)
    return { r = r, shown = #r.t, summary = DiodeRectifier.summary(r, values) }
end

local function advance(sim)
    local n = #sim.r.t
    sim.shown = sim.shown >= n and 1 or math.min(n, sim.shown + math.ceil(n / FRAMES))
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

local function params(_sim, apply)
    local d
    local fields = {}
    for i, def in ipairs(DiodeRectifier.PARAMS) do
        fields[i] = {
            description = _(def.title) .. (def.unit ~= "" and " (" .. def.unit .. ")" or ""),
            text = ("%.10g"):format(values[def.id]),
        }
    end
    d = MultiInputDialog:new{
        title = _("Rectifier parameters"),
        fields = fields,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
            { text = _("Apply"), is_enter_default = true, callback = function()
                local typed = d:getFields()
                UIManager:close(d)
                for i, def in ipairs(DiodeRectifier.PARAMS) do
                    local v = tonumber(typed[i]) or values[def.id]
                    v = math.max(def.min, math.min(def.max, v))
                    values[def.id] = def.whole and Mat.round(v) or v
                end
                apply(make())
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

function App:launchApp()
    SimWindow.open{
        title = _("Diode rectifier"), make = make, advance = advance, scene = scene, formulas = formulas,
        params = params, export = function(sim) return LatexArt.tikz(scene(sim)) end, fps = 8,
    }
end

return App
