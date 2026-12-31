-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Is UniOS complete? The screen of apps/kos/completeness.lua: one button starts the check, the list shows what it found.
]]
local Completeness = require("apps/kos/completeness")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local Plugin = WidgetContainer:extend{ name = "completeness", is_doc_only = false }

function Plugin:init()
    Dispatcher:registerAction("show_completeness", {
        category = "none", event = "ShowCompleteness", title = _("Is UniOS complete?"), general = true,
    })
    self.ui.menu:registerToMainMenu(self)
end

function Plugin:addToMainMenu(menu_items)
    menu_items.completeness = { text = _("Is UniOS complete?"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

function Plugin:onShowCompleteness()
    self:launchApp()
    return true
end

local function android()
    return require("apps/kos/claudeprograms").screen("zn.masih.apps.BuiltInCheckActivity", {})
end

function Plugin:start()
    if self.window then (self.window.moved_to or self.window):close(true) end
    Completeness.run(function()
        self:launchApp()
        -- Android opens the pages next. Coming back shows both results.
        android()
    end)
end

--- Failures first, then the rest in the order of the check.
local function sorted(list)
    local out = {}
    for _, bad in ipairs{ true, false } do
        for _i, r in ipairs(list) do
            if (r.state == "fail" or r.state == "opening") == bad then out[#out + 1] = r end
        end
    end
    return out
end

local STATES = { ok = "✓", there = _("there"), removed = _("taken off"), fail = "✗", opening = "✗" }

function Plugin:items()
    local own, other = Completeness.results(), Completeness.androidResults()
    local wanted = #Completeness.PROGRAMS + #Completeness.PARTS
    local good, bad, left = Completeness.count(own, wanted)
    local good2, bad2 = Completeness.count(other)
    local interrupted = own[#own] and own[#own].state == "opening"
    local items = {
        { text = interrupted and _("Go on with the check") or _("Open every program now"), bold = true,
          mandatory = T(_("about %1 min"), math.ceil((#Completeness.PROGRAMS * 1.5 + 40) / 60)), callback = function() UIManager:nextTick(function() self:start() end) end },
        { text = _("Only the pages, screens and big files"), callback = function()
            if not android() then UIManager:show(InfoMessage:new{ text = _("This part runs only in the Android app."), timeout = 3 }) end
        end },
        { text = #own == 0 and _("UniOS's programs: not checked yet") or T(_("UniOS's programs: %1 work, %2 do not, %3 not checked"), good, bad, left), select_enabled = false },
    }
    local function add(list)
        for _i, r in ipairs(sorted(list)) do
            items[#items + 1] = { text = r.title, mandatory = STATES[r.state] or r.state,
                callback = function() UIManager:show(InfoMessage:new{ text = r.title .. "\n\n" .. (r.detail ~= "" and r.detail or _("It opened without an error.")) }) end }
        end
    end
    add(own)
    items[#items + 1] = { text = #other == 0 and _("Pages, screens and files: not checked yet") or T(_("Pages, screens and files: %1 work, %2 do not"), good2, bad2), select_enabled = false }
    add(other)
    return items
end

function Plugin:launchApp()
    self.window = require("apps/kos/listwindow").list{
        title = _("Is UniOS complete?"),
        items = function() return self:items() end,
        on_close = function() self.window = nil end,
    }
end

function Plugin:onResume()
    if self.window then self.window:reload() end
end

return Plugin
