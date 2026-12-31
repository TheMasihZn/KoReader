-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
DJAI: songs taken apart into vocals and instruments, to play along with. The program itself is an Android screen of
UniOS (module djai of the Android repository, zn.masih.djai.DjaiActivity); this opens it.
]]
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "djai", is_doc_only = false }

function App:launchApp()
    if not require("apps/kos/claudeprograms").screen("zn.masih.djai.DjaiActivity", {}) then
        UIManager:show(InfoMessage:new{ text = _("DJAI is not in this version. Update UniOS and try again.") })
    end
end

return App
