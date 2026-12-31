-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The sandbox for Android apps (folder sandbox/ of the Android repository) is an app of its own, because the apps in it must not
have UniOS's rights. With UniOS on the phone it has no icon of its own: this opens it. So at each start UniOS tells both parts
that it does; without that they keep one icon, as they do on a phone without UniOS.
]]
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local SANDBOX, CHOOSER = "zn.masih.sandbox", "zn.masih.sandboxpick"

local App = WidgetContainer:extend{ name = "sandbox", is_doc_only = false }

local told = false
function App:init()
    if told or not require("device"):isAndroid() then return end
    told = true
    UIManager:scheduleIn(5, function() -- not while UniOS starts
        for _i, package in ipairs{ SANDBOX, CHOOSER } do
            require("apps/kos/androidapps").tell(package, "zn.masih.sandbox.ICON", { "unios" })
        end
    end)
end

function App:launchApp()
    if not require("device"):isAndroid() then
        return UIManager:show(InfoMessage:new{ text = _("The sandbox runs apps of an Android phone.") })
    end
    if require("apps/kos/androidapps").open(SANDBOX) then return end
    UIManager:show(InfoMessage:new{ text = _("The sandbox is not installed. Open Modules and install UniOS-sandbox and UniOS-sandboxAdd there, or open the two files once.") })
end

return App
