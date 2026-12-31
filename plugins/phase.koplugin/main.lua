-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Phase app: where the records of UniOS sit between t₀ (the first record) and t₋₀ (now), apps/kos/phase.lua.

Records are the lines of the change journal (minute resolution), otherwise the versions in the change log
(day resolution), otherwise the versions this file was built with. The bundle copies both files into this
plugin's folder; in a source checkout they are doc/changeJournal.md and kos/CHANGELOG.md.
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

local BUILT_WITH = "## 0.1.0 (2026-11-17)\n## 0.5.0 (2026-11-17)\n## 0.6.0 (2026-11-30)\n"

local PhaseApp = WidgetContainer:extend{ name = "kosPhase", is_doc_only = false }

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

--- Oldest first, and where they came from.
function PhaseApp.records(dir)
    dir = dir or "."
    local j = readFile(dir .. "/changeJournal.md") or readFile("doc/changeJournal.md")
    local r = j and Phase.recordsFromJournal(j) or {}
    if #r >= 2 then return r, _("change journal") end
    local c = readFile(dir .. "/CHANGELOG.md") or readFile("kos/CHANGELOG.md")
    r = c and Phase.recordsFromChangelog(c) or {}
    if #r >= 1 then return r, _("change log") end
    return Phase.recordsFromChangelog(BUILT_WITH), _("built-in list")
end

local function span(seconds)
    seconds = math.max(0, seconds)
    if seconds < 3600 then return T(_("%1 min"), math.floor(seconds / 60)) end
    if seconds < 86400 * 2 then return T(_("%1 h"), string.format("%.1f", seconds / 3600)) end
    return T(_("%1 days"), string.format("%.1f", seconds / 86400))
end

function PhaseApp:launchApp()
    local zoom = 1
    local win
    local function build(w, width, height)
        local face = Font:getFace("infont", 16)
        local recs, source = PhaseApp.records(self.path)
        local n = #recs
        local now = os.time()
        local first, last = recs[1], recs[n]
        local p = Phase.ofTime(last.time, first.time, now)
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("tfont", 28), width = width, alignment = "center",
            text = Phase.describe(p) })
        table.insert(group, TextBoxWidget:new{ face = face, width = width, alignment = "center", text = Phase.ring(p, 21) })
        table.insert(group, TextBoxWidget:new{ face = face, width = width, text = T(_(
            "The last record (%1) on the span from the first record t₀ to now, t₋₀.\n∂_t(t₋₁ → t₋₀) = %2: the time since the last record. When it is 0, the last record is now.\n%3 records, from the %4."),
            Phase.label(n, n), span(now - last.time), n, source) })
        local dz, pz = Phase.zoom(zoom)
        table.insert(group, TextBoxWidget:new{ face = face, width = width, text = T(_(
            "Zoom %1: decade 10^%2, %3\n%4"), zoom, dz, Phase.describe(pz), Phase.ring(pz, 21)) })
        table.insert(group, ButtonTable:new{ width = width, show_parent = w, buttons = {{
            { text = _("Records"), callback = function()
                local lines = {}
                for k = n, 1, -1 do
                    lines[#lines + 1] = string.format("%s   %s   %s\n    %s", Phase.label(k, n),
                        os.date("!%Y-%m-%d %H:%M", recs[k].time), Phase.describe(Phase.ofTime(recs[k].time, first.time, now)), recs[k].label)
                end
                table.insert(lines, 1, T(_("t₋₀   now   %1"), os.date("!%Y-%m-%d %H:%M", now)))
                UIManager:show(require("ui/widget/textviewer"):new{ title = _("Records, newest first"),
                    text = table.concat(lines, "\n") })
            end },
            { text = _("Zoom…"), callback = function()
                local d
                d = InputDialog:new{ title = _("Zoom (1 = natural size)"), input = tostring(zoom), buttons = {{
                    { text = _("Cancel"), callback = function() UIManager:close(d) end },
                    { text = _("Set"), is_enter_default = true, callback = function()
                        local v = tonumber(d:getInputText()); UIManager:close(d)
                        if v and v > 0 then zoom = v end
                        win:refresh()
                    end },
                }} }
                UIManager:show(d)
                d:onShowKeyboard()
            end },
        }} })
        return group
    end
    win = AppWindow:open{ title = _("Phase"), build = build }
end

return PhaseApp
