-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS on a laptop: the program is an app of its own inside UniOS's APK (module door of the Android repository). This opens the
Android screen that installs it when it is wanted, and starts it (zn.masih.apps.LaptopActivity).
]]
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "laptop", is_doc_only = false }

function App:launchApp()
    if not require("apps/kos/claudeprograms").screen("zn.masih.apps.LaptopActivity", {}) then
        UIManager:show(InfoMessage:new{ text = _("UniOS on a laptop is not in this version. Update UniOS and try again.") })
    end
end

return App
