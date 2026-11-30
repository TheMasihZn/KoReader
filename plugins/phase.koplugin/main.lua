--[[--
Phase app: one number for where KOReader OS stands on its cycle (apps/kos/phase.lua).

Versions come from kos/CHANGELOG.md when the install has it, otherwise from kos/VERSION, otherwise from the
version this file was built with. The end of the cycle (t₋₀) is the setting kos_phase_target ("1.0.0").
]]
local AppWindow = require("apps/kos/appwindow")
local ButtonTable = require("ui/widget/buttontable")
local Font = require("ui/font")
local InputDialog = require("ui/widget/inputdialog")
local Phase = require("apps/kos/phase")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local BUILT_WITH = "0.6.0"

local PhaseApp = WidgetContainer:extend{ name = "kosPhase", is_doc_only = false }

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

--- Newest first.
function PhaseApp.versions()
    local log = readFile("kos/CHANGELOG.md")
    local list = log and Phase.versionsFromChangelog(log) or {}
    if #list == 0 then
        local v = readFile("kos/VERSION")
        list = { (v and v:match("[%d%.]+")) or BUILT_WITH }
    end
    return list
end

local function target() return G_reader_settings:readSetting("kos_phase_target") or "1.0.0" end

local function ask(title, value, hint, done)
    local d
    d = InputDialog:new{ title = title, input = value, input_hint = hint, buttons = {{
        { text = _("Cancel"), callback = function() UIManager:close(d) end },
        { text = _("Set"), is_enter_default = true, callback = function()
            local v = d:getInputText(); UIManager:close(d); done(v)
        end },
    }} }
    UIManager:show(d)
    d:onShowKeyboard()
end

function PhaseApp:launchApp()
    local zoom = 1
    local win
    local function build(w, width, height)
        local face = Font:getFace("infont", 16)
        local big = Font:getFace("tfont", 28)
        local vs = PhaseApp.versions()
        local now = vs[1]
        local p, reached = Phase.ofVersion(now, target())
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, TextBoxWidget:new{ face = big, width = width, alignment = "center",
            text = reached and "t₋₀" or Phase.describe(p) })
        table.insert(group, TextBoxWidget:new{ face = face, width = width, alignment = "center",
            text = Phase.ring(reached and 0 or p, 21) })
        table.insert(group, TextBoxWidget:new{ face = face, width = width, text = T(_(
            "Version %1, frame %2 of the change log. The cycle ends at %3 (t₋₀, the same point as t₀ seen from the other side).\nphase = version · 1/target"),
            now, #vs, target()) })
        local dz, pz = Phase.zoom(zoom)
        table.insert(group, TextBoxWidget:new{ face = face, width = width, text = T(_(
            "Zoom %1: decade 10^%2, %3\n%4"), zoom, dz, Phase.describe(pz), Phase.ring(pz, 21)) })
        table.insert(group, ButtonTable:new{ width = width, show_parent = w, buttons = {
            {
                { text = _("End of the cycle…"), callback = function()
                    ask(_("Target version (t₋₀)"), target(), "1.0.0", function(v)
                        if Phase.versionValue(v) then G_reader_settings:saveSetting("kos_phase_target", v) end
                        win:refresh()
                    end)
                end },
                { text = _("Zoom…"), callback = function()
                    ask(_("Zoom (1 = natural size)"), tostring(zoom), "250", function(v)
                        if tonumber(v) and tonumber(v) > 0 then zoom = tonumber(v) end
                        win:refresh()
                    end)
                end },
            },
            {
                { text = _("Versions so far"), callback = function()
                    UIManager:show(require("ui/widget/textviewer"):new{ title = _("Frames (versions)"),
                        text = table.concat(vs, "\n") })
                end },
            },
        } })
        return group
    end
    win = AppWindow:open{ title = _("Phase"), build = build }
end

return PhaseApp
