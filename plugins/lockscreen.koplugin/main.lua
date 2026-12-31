-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Lock screen. On Android it is a screen of Android (module lockscreen of the Android repository), where the face is made.
On a Kindle and other devices this shows the face and switches it on as the sleep picture (apps/kos/lockface.lua).
]]
local ButtonDialog = require("ui/widget/buttondialog")
local Device = require("device")
local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange = require("ui/gesturerange")
local Geom = require("ui/geometry")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

local App = WidgetContainer:extend{ name = "lockscreen", is_doc_only = false }

--- The whole screen as it will be while the device sleeps; any touch or key ends it.
function App:preview()
    local w, h = Screen:getWidth(), Screen:getHeight()
    local view = InputContainer:new{ require("apps/kos/lockface").widget(w, h), dimen = Geom:new{ x = 0, y = 0, w = w, h = h }, covers_fullscreen = true, modal = true }
    view.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = view.dimen } } }
    if Device:hasKeys() then view.key_events = { Tap = { { Device.input.group.Any } } } end
    function view:onTap() UIManager:close(self, "full") return true end
    UIManager:show(view, "full")
end

function App:choose()
    local LockFace = require("apps/kos/lockface")
    local face, own = LockFace.load(Screen:getWidth(), Screen:getHeight())
    local on = G_reader_settings:readSetting("screensaver_type") == "lockface"
    local dialog
    local function set(f) return function() UIManager:close(dialog) f() self:choose() end end
    local buttons = {
        { { text = on and _("✓ Stays on the screen while asleep") or _("Keep it on the screen while asleep"), callback = set(function()
            if on then
                G_reader_settings:saveSetting("screensaver_type", G_reader_settings:readSetting("kos_lockface_before") or "disable")
            else
                G_reader_settings:saveSetting("kos_lockface_before", G_reader_settings:readSetting("screensaver_type"))
                G_reader_settings:saveSetting("screensaver_type", "lockface")
            end
        end) } },
    }
    if Device:hasEinkScreen() then
        local ink = G_reader_settings:nilOrTrue("kos_lockface_ink")
        buttons[2] = { { text = ink and _("✓ Dark faces as ink on white paper") or _("Dark faces as ink on white paper"), callback = set(function() G_reader_settings:saveSetting("kos_lockface_ink", not ink) end) } }
    end
    buttons[#buttons + 1] = {
        { text = _("Close"), id = "close", callback = function() UIManager:close(dialog) end },
        { text = _("Show it now"), callback = function() UIManager:close(dialog) self:preview() end },
    }
    dialog = ButtonDialog:new{
        title = own and T(_("The face from your phone, drawn anew every %1 min."), face.minutes)
            or _("No face of your own here yet: this is the first one. Make yours on the phone; it is the folder Q/lockScreen."),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function App:launchApp()
    if not Device:isAndroid() then return self:choose() end
    if not require("apps/kos/claudeprograms").screen("zn.masih.lockscreen.LockScreenActivity", {}) then
        UIManager:show(InfoMessage:new{ text = _("The lock screen is not in this version. Update UniOS and try again.") })
    end
end

return App
