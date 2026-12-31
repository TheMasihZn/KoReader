-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Corridor: a UniOS inside a window of UniOS (apps/kos/corridor.lua). Each start opens one more.
]]
local WidgetContainer = require("ui/widget/container/widgetcontainer")

local App = WidgetContainer:extend{ name = "corridor", is_doc_only = false }

function App:launchApp() require("apps/kos/corridorown").open() end

return App
