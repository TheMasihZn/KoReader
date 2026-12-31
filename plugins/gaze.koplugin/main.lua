-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Gaze: shows where each eye looks. All of it is Android (module gaze of the Android repository, zn.masih.gaze): the camera, the
models, the lessons and the ring, which that module draws over KOReader's window too. This opens its settings.
]]
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "gaze", is_doc_only = false }

function App:init() require("apps/kos/gaze").register() end

function App:launchApp()
    if not require("apps/kos/claudeprograms").screen("zn.masih.gaze.GazeActivity", {}) then
        UIManager:show(InfoMessage:new{ text = _("Gaze is not in this version. Update UniOS and try again.") })
    end
end

return App
