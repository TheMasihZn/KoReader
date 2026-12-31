-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Docs: the documentation of UniOS (apps/kos/docs.lua) as a program, the viewer of .md files (apps/kos/docpage.lua), and the page UniOS opens in.
That page is <Q>/docs/UniOS.md; setting kos_docs_start: another path, or false for none.
]]
local Docs = require("apps/kos/docs")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "docs", is_doc_only = false }

local started = false

function App:init()
    require("apps/kos/filehandlers"):register{ id = "docs", title = _("Docs"), extensions = { "md", "markdown" }, open = function(file) require("apps/kos/docpage").open(file) end }
    if started then return end
    started = true
    if not require("libs/libkoreader-lfs").attributes(Docs.PAGES[1]) then return end -- a UniOS that was put together without its pages
    local page = G_reader_settings:readSetting("kos_docs_start")
    UIManager:scheduleIn(1, function() -- the desktop is there by then
        Docs.install(function()
            if page ~= false and not self.ui.document then Docs.open(page) end
        end)
    end)
end

function App:launchApp() Docs.open() end

return App
