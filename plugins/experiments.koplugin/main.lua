-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Experiments app. Every input has its own control (a number spinner), every output is recalculated as soon
as an input changes, and the formulas are shown in Masih notation. Runs are appended to
<home>/experiments/archimedes.record.csv (the same "experiments" folder as on the shared drive).
]]
local AppWindow = require("apps/kos/appwindow")
local Archimedes = require("apps/kos/archimedes")
local ButtonTable = require("ui/widget/buttontable")
local Font = require("ui/font")
local Home = require("apps/kos/home")
local InfoMessage = require("ui/widget/infomessage")
local SpinWidget = require("ui/widget/spinwidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local T = require("ffi/util").template

local Experiments = WidgetContainer:extend{ name = "kosExperiments", is_doc_only = false }

local function inputs()
    local t = G_reader_settings:readSetting("kos_archimedes_inputs")
    if type(t) ~= "table" then t = Archimedes.defaults() end
    return t
end

local function f(x, unit) return x and (string.format("%.4g", x) .. (unit and (" " .. unit) or "")) or "—" end

local function logRun(inp, r)
    local d = Home.get() .. "/experiments"
    if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
    local p = d .. "/archimedes.record.csv"
    local new = lfs.attributes(p, "mode") ~= "file"
    local fh = io.open(p, "a")
    if not fh then return nil end
    if new then fh:write(Archimedes.CSV_HEADER, "\n") end
    fh:write(Archimedes.csvLine(inp, r), "\n")
    fh:close()
    return p
end

function Experiments:launchApp()
    local win
    local function build(w, width, height)
        local inp = inputs()
        local r = Archimedes.compute(inp)
        local face = Font:getFace("infont", 15)
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("tfont", 20), width = width,
            text = r.volume and T(_("Volume_object = %1 (method %2)"), f(r.volume, "cm³"), r.method) or _("Volume_object = —") })
        table.insert(group, TextBoxWidget:new{ face = face, width = width, text = T(_(
            "A %1 · B %2 · C %3\nDensity_object = %4 · Buoyant_Force = %5%6"),
            f(r.A), f(r.B), f(r.C), f(r.density_object, "g/cm³"), f(r.buoyant_force, "N"),
            r.spread and T(_("\nThe methods differ by %1 %."), string.format("%.1f", r.spread * 100)) or "") })
        local rows = {}
        for _i, spec in ipairs(Archimedes.INPUTS) do
            rows[#rows + 1] = {{ text = spec.name .. " = " .. f(tonumber(inp[spec.id]), spec.unit), callback = function()
                local is_density = spec.id == "density_water"
                UIManager:show(SpinWidget:new{
                    title_text = spec.name .. " (" .. spec.unit .. ")",
                    value = tonumber(inp[spec.id]) or 0,
                    value_min = is_density and 0.9 or 0, value_max = is_density and 1.1 or 100000,
                    value_step = is_density and 0.001 or 0.1, value_hold_step = is_density and 0.01 or 10,
                    precision = is_density and "%.3f" or "%.1f",
                    callback = function(spin)
                        inp[spec.id] = spin.value
                        G_reader_settings:saveSetting("kos_archimedes_inputs", inp)
                        win:refresh()
                    end,
                })
            end }}
        end
        rows[#rows + 1] = {
            { text = _("Formulas"), callback = function()
                UIManager:show(require("ui/widget/textviewer"):new{ title = _("Archimedes"),
                    text = table.concat(Archimedes.FORMULAS, "\n\n") .. "\n\n" .. _(
                        "Kitchen scale (C): put a container of water on the scale, tare to 0, hang the object on a thin thread fully under water, touching neither the sides nor the bottom. The reading in grams is the displaced water.") })
            end },
            { text = _("Log this run"), callback = function()
                local p = logRun(inp, r)
                UIManager:show(InfoMessage:new{ text = p and T(_("Added to %1"), p) or _("Could not write the log."), timeout = 3 })
            end },
            { text = _("Reset"), callback = function()
                G_reader_settings:saveSetting("kos_archimedes_inputs", Archimedes.defaults())
                win:refresh()
            end },
        }
        table.insert(group, ButtonTable:new{ buttons = rows, width = width, show_parent = w })
        return group
    end
    win = AppWindow:open{ title = _("Experiments · Archimedes"), build = build }
end

return Experiments
