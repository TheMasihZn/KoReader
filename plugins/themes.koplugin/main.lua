local AppRegistry = require("apps/kos/appregistry")
local AppWindow = require("apps/kos/appwindow")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local InputDialog = require("ui/widget/inputdialog")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local Theme = require("apps/kos/theme")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Plugin = WidgetContainer:extend{ name = "kosThemes", is_doc_only = false }

local CHOICES = {
    style = { "material", "classic" },
    contrastMode = { "soft", "balanced", "crisp" },
    grayTint = { "cool", "neutral" },
    elevation = { 0, 1, 2, 3, 4, 5 },
    gradient = { true, false },
    fontSize = { 14, 17, 20, 24 }, lineWidth = { 1, 2, 3, 4 }, cornerRadius = { 0, 6, 10, 14, 20 }, spacing = { 4, 8, 12, 16 },
    iconSize = { "small", "medium", "large" }, invert = { true, false }, accent = { "gray", "black" },
}
local ORDER = { "style", "contrastMode", "grayTint", "elevation", "gradient", "fontSize", "lineWidth", "cornerRadius", "spacing", "iconSize", "invert", "accent" }

function Plugin:launchApp()
    local scope = "default"
    local win
    local function pick(key)
        local dlg
        local rows = {}
        for _i, v in ipairs(CHOICES[key]) do
            rows[#rows + 1] = {{ text = tostring(v), callback = function() UIManager:close(dlg); Theme.set(scope, key, v); win:refresh() end }}
        end
        rows[#rows + 1] = {{ text = _("Back to default"), callback = function() UIManager:close(dlg); Theme.clear(scope, key); win:refresh() end }}
        dlg = ButtonDialog:new{ title = key, buttons = rows }
        UIManager:show(dlg)
    end
    local function build(w, width, height)
        local theme = scope == "default" and Theme.default() or Theme.forApp(scope)
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, TextBoxWidget:new{ face = Font:getFace("infont", 15), width = width,
            text = (scope == "default") and _("Default look for every app.") or (_("Look for ") .. scope .. _(" only; anything not set here follows the default.")) })
        local rows = {{{ text = _("Editing: ") .. scope, callback = function()
            local dlg; local r = {{ { text = _("Default (every app)"), callback = function() UIManager:close(dlg); scope = "default"; win:refresh() end } }}
            for _i, a in ipairs(AppRegistry:getApps()) do r[#r + 1] = {{ text = a.title, callback = function() UIManager:close(dlg); scope = a.title; win:refresh() end }} end
            dlg = ButtonDialog:new{ title = _("Which app?"), buttons = r }; UIManager:show(dlg)
        end }}}
        for _i, key in ipairs(ORDER) do rows[#rows + 1] = {{ text = key .. ":  " .. tostring(theme[key]), callback = function() pick(key) end }} end
        rows[#rows + 1] = {{ text = _("Save as…"), callback = function()
            local d; d = InputDialog:new{ title = _("Theme name"), buttons = {{ { text = _("Cancel"), callback = function() UIManager:close(d) end },
                { text = _("Save"), is_enter_default = true, callback = function() local n = d:getInputText(); UIManager:close(d); if n ~= "" then Theme.saveAs(n) end end } }} }
            UIManager:show(d); d:onShowKeyboard()
        end }, { text = _("Use saved…"), callback = function()
            local dlg; local r = {}
            for _i, n in ipairs(Theme.names()) do r[#r + 1] = {{ text = n, callback = function() UIManager:close(dlg); Theme.use(n); win:refresh() end }} end
            if #r == 0 then r[1] = {{ text = _("None saved yet"), enabled = false }} end
            dlg = ButtonDialog:new{ title = _("Saved themes"), buttons = r }; UIManager:show(dlg)
        end }}
        local list = ButtonTable:new{ buttons = rows, width = width, show_parent = w }
        local room = height - group:getSize().h
        w.cropping_widget = nil
        if math.max(0, list:getSize().h - room) > 0 then -- longer than the window: scroll, so that the taskbar stays on screen
            list:free()
            list = ButtonTable:new{ buttons = rows, width = width - ScrollableContainer:getScrollbarWidth(), show_parent = w }
            list:setupGridScrollBehaviour()
            w.cropping_widget = ScrollableContainer:new{
                dimen = Geom:new{ w = width, h = room }, show_parent = w,
                step_scroll_grid = list:getStepScrollGrid(), list,
            }
            list = w.cropping_widget
        end
        table.insert(group, list)
        group:resetLayout() -- it was measured without the list
        local rest = math.max(0, height - group:getSize().h)
        if rest > 0 then -- shorter than the window: keep the taskbar at the bottom
            table.insert(group, VerticalSpan:new{ width = rest })
            group:resetLayout()
        end
        return group
    end
    win = AppWindow:open{ title = _("Themes"), build = build }
end

return Plugin
