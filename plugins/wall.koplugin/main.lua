-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The endless table (apps/kos/wall.lua): programs as live sheets on a table that is closed in both directions.
]]
local WidgetContainer = require("ui/widget/container/widgetcontainer")

local App = WidgetContainer:extend{ name = "wall", is_doc_only = false }

function App:launchApp() require("apps/kos/wall").open() end

return App
