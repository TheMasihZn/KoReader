-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Characters: the icon window (apps/kos/iconeditor.lua) without an icon to change. As GNOME's program of this name in Linux.
]]
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "characters", is_doc_only = false }

function App:init() self.ui.menu:registerToMainMenu(self) end

function App:addToMainMenu(menu_items)
    menu_items.characters = { text = _("Characters"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

function App:launchApp()
    return require("apps/kos/iconeditor").open{ title = _("Characters"), about = _("Characters and symbols"), tile = "none" }
end

return App
