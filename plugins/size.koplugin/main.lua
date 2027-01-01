-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Size: the two controls of the quantum side by side, zoom and padding (apps/kos/ui/quantum.lua). The whole system follows when the finger rests.
Below them the power of the UI: how much of the time it may count and paint while a finger moves things (apps/kos/ui/pictures.lua).
]]
local AppWindow = require("apps/kos/appwindow")
local Controls = require("apps/kos/ui/controls")
local Pictures = require("apps/kos/ui/pictures")
local Quantum = require("apps/kos/ui/quantum")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Plugin = WidgetContainer:extend{ name = "kosSize", is_doc_only = false }

local LEAST, HIGH = 6, 12 -- quanta that a page is wide and high at least: larger ones leave no room for this window, or for a question above the keyboard

function Plugin:launchApp()
    local win
    local chosen = {} -- what the fingers say; it is used when they rest
    local function read()
        chosen.padding = Quantum.padding()
        chosen.zoom = Quantum.rows(1)
        chosen.power = Pictures.power()
    end
    read()
    local function use()
        chosen.waiting = nil
        local step = math.max(1, math.floor(chosen.zoom / Quantum.per(chosen.padding) + 0.5))
        if step == Quantum.px() and chosen.padding == Quantum.padding() then return end
        Quantum.set{ step = step ~= Quantum.px() and step or nil, padding = chosen.padding }
        read()
        if win then win:refresh() end
    end
    self.use = use -- for tests

    local function build(window, width, height)
        win = window
        if not chosen.waiting then read() end -- something else may have changed them
        local per, screen = Quantum.per(chosen.padding), require("device").screen
        local most = math.max(Quantum.px(), Quantum.standard(), math.floor(math.min(screen:getWidth() / LEAST, screen:getHeight() / HIGH) / per))
        local panel = Controls.new{ width = width, height = height, state = chosen, show_parent = window, specs = {
            { key = "zoom", name = _("Zoom"), min = math.min(Quantum.least(), Quantum.px()) * per, max = most * per, step = per, unit = _("pixels") },
            { key = "padding", name = _("Padding"), min = 0, max = 3, step = 1 },
            { key = "power", name = _("Power of the UI"), min = 1, max = 100, step = 1, unit = "%" },
        }, changed = function(key)
            if key == "power" then Pictures.power(chosen.power) return end
            if key == "padding" then chosen.zoom = Quantum.per(chosen.padding) * Quantum.px() end
            chosen.waiting = true
            UIManager:unschedule(use)
            UIManager:scheduleIn(0.6, use)
        end }
        return panel
    end
    win = AppWindow:open{ title = _("Size"), max_content_dp = 520, build = build }
    return win
end

return Plugin
