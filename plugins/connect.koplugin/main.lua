-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS Connect (Zorin Connect with commands and the layout log; folder connect/ of the Android repository) is an app of its own, so
that the same file can be installed on every other phone. This opens it, and installs it from UniOS's own folder when it is missing.
]]
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local PACKAGE = "zn.masih.unios.connect"
local VERSION = 1 -- versionCode in connect/build.gradle.kts

local App = WidgetContainer:extend{ name = "connect", is_doc_only = false }

local function install(file)
    G_reader_settings:saveSetting("kos_connect_offered", VERSION)
    require("apps/kos/openfile").choice("android", file).open()
end

function App:launchApp()
    if not require("device"):isAndroid() then
        return UIManager:show(InfoMessage:new{ text = _("UniOS Connect runs on Android phones. A computer takes part with KDE Connect or Zorin Connect.") })
    end
    local Voice = require("apps/kos/voicecommands")
    local file = self.path .. "/UniOS-connect.apk"
    if not require("libs/libkoreader-lfs").attributes(file, "mode") then file = nil end
    -- a newer one is offered once; Android itself refuses an older one or another signature
    if file and G_reader_settings:readSetting("kos_connect_offered") ~= VERSION then
        return UIManager:show(ConfirmBox:new{
            text = _("UniOS Connect is an app of its own. Install it now? Android asks once more."),
            ok_text = _("Install"),
            ok_callback = function() install(file) end,
            cancel_callback = function() Voice.openApp(PACKAGE) end,
        })
    end
    if Voice.openApp(PACKAGE) then return end
    if file then return install(file) end
    UIManager:show(InfoMessage:new{ text = _("UniOS Connect is not installed. Open the file UniOS-connect.apk once.") })
end

return App
