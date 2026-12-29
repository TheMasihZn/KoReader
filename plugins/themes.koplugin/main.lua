--[[--
Themes: a theme is a list of colours, and here each of them is chosen (apps/kos/theme.lua). A change is seen at once everywhere.
]]
local AppWindow = require("apps/kos/appwindow")
local Controls = require("apps/kos/ui/controls")
local Style = require("apps/kos/winstyle")
local Theme = require("apps/kos/theme")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Plugin = WidgetContainer:extend{ name = "kosThemes", is_doc_only = false }

--- What each colour is for, shown with the parts of UniOS that have it.
local function sample(width)
    local dp = Style.dp
    local Sample = Style.panel():extend{}
    function Sample:draw(p)
        local c = p.c
        p:rect(0, 0, width, self.height, c.card)
        local third, h, y = math.floor((width - dp(24)) / 3), dp(34), dp(10)
        local function under(i, text) p:text(text, dp(12) + (i - 1) * third, y + h + dp(4), third, c.text2, { size = 12, align = "center" }) end
        local function middle(i) return dp(12) + math.floor((i - 0.5) * third) end
        local bw = math.min(third - dp(12), dp(92))
        p:round(middle(1) - math.floor(bw / 2), y, bw, h, dp(4), c.accent)
        p:text(_("Button"), middle(1) - math.floor(bw / 2), y, bw, Style.dark() and { 0, 0, 0 } or { 255, 255, 255 }, { size = 14, align = "center", middle = h })
        under(1, _("Primary"))
        local x0, w = middle(2) - math.floor(bw / 2), math.max(1, dp(2))
        for x = 0, bw - 1 do
            local function at(k) return y + math.floor(h / 2 - (h / 2 - w) * math.sin((x / bw * 2 + k) * math.pi)) end
            p:rect(x0 + x, at(0), w, w, c.accent)
            p:rect(x0 + x, at(0.5), w, w, c.opposite)
        end
        under(2, _("Secondary"))
        p:round(middle(3) - math.floor(h / 2), y, h, h, math.floor(h / 2), c.on)
        local size = dp(20)
        p:icon("ui.check", middle(3) - math.floor(size / 2), y + math.floor((h - size) / 2), size)
        under(3, _("Tertiary"))
    end
    return Sample:new{ width = width, height = dp(72) }
end

function Plugin:launchApp()
    local win, theme, panel, known, waiting
    -- The controls always show the theme that is used now, also when something else switched it.
    local state = setmetatable({}, { __newindex = function() end, __index = function(_t, key)
        local now = Theme.current()
        return key == "theme" and now.name or now.colors[key]
    end })
    local function everywhere() -- once for all changes of one moment: the whole screen has the colours
        if waiting then return end
        waiting = true
        UIManager:nextTick(function() waiting = nil UIManager:setDirty("all", "ui") end)
    end
    local function again() panel = nil if win then win:refresh() end everywhere() end

    local function controls(width, height)
        theme = Theme.current()
        local names, by, specs = {}, {}, {}
        for i, t in ipairs(Theme.list()) do names[i], by[t.name] = t.name, t.id end
        known = table.concat(names, "\n")
        specs[1] = { key = "theme", name = _("Theme"), options = names }
        for _i, c in ipairs(Theme.COLORS) do
            specs[#specs + 1] = { key = c[1], name = _(c[2]), type = "color", standard = function()
                for _j, t in ipairs(Theme.THEMES) do if t.id == theme.id then return t.colors[c[1]] end end
            end }
        end
        panel = Controls.new{ width = width, height = height, specs = specs, state = state, show_parent = win, changed = function(key, value)
            if key == "theme" then
                Theme.choose(by[value])
                theme = Theme.current()
                UIManager:nextTick(function() win:refresh() end) -- the same controls, a finger may be on them; other buttons
            else
                Theme.setColor(theme.id, key, value)
            end
            everywhere()
        end }
        return panel
    end

    local function add()
        local dialog
        dialog = require("ui/widget/inputdialog"):new{ title = _("Name of the new theme"), buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Add"), is_enter_default = true, callback = function()
                local name = dialog:getInputText():match("^%s*(.-)%s*$")
                UIManager:close(dialog)
                for _i, t in ipairs(Theme.list()) do if t.name == name then name = "" end end
                if name == "" then
                    UIManager:show(require("ui/widget/infomessage"):new{ text = _("Please give it a name no other theme has.") })
                    return
                end
                Theme.add(name)
                again()
            end },
        }} }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end

    local function build(window, width, height)
        win = window
        local colours, names = panel, {}
        for i, t in ipairs(Theme.list()) do names[i] = t.name end
        if colours and theme.id == Theme.current().id and table.concat(names, "\n") == known then
            colours.show_parent = window
            colours:setWidth(width, height)
        else colours = controls(width, height) end
        local entry
        for _i, t in ipairs(Theme.list()) do if t.id == theme.id then entry = t end end
        local row = { { text = _("Add a theme"), callback = add },
            { text = _("Standard colours"), enabled_func = function()
                for _i, t in ipairs(Theme.list()) do if t.id == theme.id then return t.changed end end
                return false
            end, callback = function() Theme.reset(theme.id) again() end } }
        if entry and entry.own then
            row[#row + 1] = { text = _("Remove"), callback = function()
                UIManager:show(require("ui/widget/confirmbox"):new{ text = require("ffi/util").template(_("Remove the theme %1?"), theme.name), ok_text = _("Remove"),
                    ok_callback = function() Theme.remove(theme.id) again() end })
            end }
        end
        return { y = {
            [1] = colours,
            [2] = sample(width),
            [-1] = require("ui/widget/buttontable"):new{ buttons = { row }, width = width, show_parent = window },
        } }
    end
    win = AppWindow:open{ title = _("Themes"), max_content_dp = 520, build = build }
    return win
end

return Plugin
