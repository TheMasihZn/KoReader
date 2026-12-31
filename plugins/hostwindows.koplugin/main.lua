-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Windows elsewhere: the switch and the key for looking at UniOS's windows from another system (apps/kos/hostserver.lua).
]]
local Services = require("apps/kos/services")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "hostwindows", is_doc_only = false }

Services.register{ id = "hostwindows", title = _("Windows elsewhere"), icon = "kos.qs.plugin", default = false,
    event = "KosServiceHostWindowsChanged", on_label = _("Can be seen"), off_label = _("Off"),
    help = _("Programs of UniOS as windows of a computer. Only through a cable or a tunnel you made, and only with the key. Off: nothing listens.") }

local why -- it doesn't run

local function follow()
    local HostServer = require("apps/kos/hostserver")
    why = nil
    if Services.enabled("hostwindows") then
        local ok, err = HostServer.start()
        if not ok then why = err logger.warn("hostwindows:", err) end
    else HostServer.stop() end
end

function App:init()
    if Services.enabled("hostwindows") then UIManager:nextTick(follow) end
end

function App:onKosServiceHostWindowsChanged()
    follow()
    if self.window then (self.window.moved_to or self.window):refresh() end
end

function App:text()
    local HostServer = require("apps/kos/hostserver")
    if why then return T(_("It could not start: %1"), why) end
    if not HostServer.running() then
        return _("Programs of UniOS as windows of your computer, side by side with its own. They keep running here.\n\nWhen it is on, this device waits for a computer that you connect with a cable or a tunnel.")
    end
    local port = HostServer.PORT
    return T(_("Key: %1\n\n1. Connect the computer. With a USB cable:\n    adb forward tcp:%2 tcp:%2\n2. Open there: %3\n\nThe page shows the windows in the browser. It also has the viewer that makes real windows of them.\n\nLooking now: %4"),
        HostServer.key(), port, "http://127.0.0.1:" .. port, HostServer.viewers())
end

function App:launchApp()
    self.window = require("apps/kos/listwindow").text{
        title = _("Windows elsewhere"),
        text = function() return self:text() end,
        on_close = function() self.window = nil end,
        buttons = function() return {{
            { text = Services.enabled("hostwindows") and _("Switch off") or _("Switch on"), callback = function()
                G_reader_settings:saveSetting(Services.key("hostwindows"), not Services.enabled("hostwindows"))
                self:onKosServiceHostWindowsChanged()
            end },
        }} end,
    }
end

return App
