--[[--
Size: the two controls of the quantum side by side, zoom and padding (apps/kos/ui/quantum.lua). The whole system follows when the finger rests.
]]
local AppWindow = require("apps/kos/appwindow")
local Controls = require("apps/kos/ui/controls")
local Quantum = require("apps/kos/ui/quantum")
local Style = require("apps/kos/winstyle")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local Plugin = WidgetContainer:extend{ name = "kosSize", is_doc_only = false }

local LEAST = 6 -- quanta that a page is wide at least: with larger ones this window itself would have no room

-- What the page holds with these two, and a row of each size: n quanta are exactly n rows.
local function sample(width, chosen)
    local step = chosen.zoom / Quantum.per(chosen.padding)
    local q, pad = chosen.zoom, chosen.padding * step
    local Sample = Style.panel():extend{}
    function Sample:draw(p)
        local c, screen = p.c, require("device").screen
        local across, down = Quantum.fit(screen:getWidth(), step, chosen.padding), Quantum.fit(screen:getHeight(), step, chosen.padding)
        p:text(T(_("%1 × %2 quanta on this screen"), across, down), Style.pad(), 0, width - 2 * Style.pad(), c.text2, { size = 14, middle = Style.q(1) })
        local x = 0
        for n = 1, 3 do
            for i = 0, 2, n do
                if i + n <= 3 and x + q <= width then
                    p:round(x + pad, Style.q(1) + i * q + pad, q - 2 * pad, n * q - 2 * pad, Style.size(4), n == 2 and c.accent or c.card)
                end
            end
            x = x + q
        end
    end
    return Sample:new{ width = width, height = Style.q(1) + 3 * q }
end

function Plugin:launchApp()
    local win
    local chosen = {} -- what the fingers say; it is used when they rest
    local function read()
        chosen.padding = Quantum.padding()
        chosen.zoom = Quantum.rows(1)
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
        local most = math.max(1, math.floor(math.min(screen:getWidth(), screen:getHeight()) / LEAST / per))
        local panel = Controls.new{ width = width, height = height, state = chosen, show_parent = window, specs = {
            { key = "zoom", name = _("Zoom"), min = per, max = most * per, step = per, unit = _("pixels") },
            { key = "padding", name = _("Padding"), min = 0, max = 3, step = 1 },
        }, changed = function(key)
            if key == "padding" then chosen.zoom = Quantum.per(chosen.padding) * Quantum.px() end
            chosen.waiting = true
            UIManager:unschedule(use)
            UIManager:scheduleIn(0.6, use)
        end }
        return { y = {
            [1] = panel,
            [2] = sample(width, chosen),
            [-1] = require("ui/widget/buttontable"):new{ buttons = { {
                { text = _("Standard size"), callback = function()
                    G_reader_settings:delSetting("kos_ui_scale")
                    G_reader_settings:delSetting("kos_padding")
                    Quantum.set{}
                    read()
                    window:refresh()
                end },
            } }, natural = true, width = width, show_parent = window },
        } }
    end
    win = AppWindow:open{ title = _("Size"), max_content_dp = 520, build = build }
    return win
end

return Plugin
