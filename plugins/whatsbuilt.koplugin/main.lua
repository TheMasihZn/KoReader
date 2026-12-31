-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What we built: one list of every action our apps and plugins added (tap = run it now,
hold = what it is and which gestures run it) and of the things that work by themselves.
The data comes from apps/kos/shortcuts.lua; this file is only the screen.
]]
local DataStorage = require("datastorage")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local Menu = require("ui/widget/menu")
local Shortcuts = require("apps/kos/shortcuts")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local WhatsBuilt = WidgetContainer:extend{
    name = "whatsbuilt",
    is_doc_only = false,
}

function WhatsBuilt:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function WhatsBuilt:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_whats_built", {
        category = "none", event = "ShowWhatsBuilt", title = _("What we built (all shortcuts)"), general = true,
    })
end

function WhatsBuilt:addToMainMenu(menu_items)
    menu_items.whatsbuilt = {
        text = _("What we built"),
        sorting_hint = "tools",
        callback = function() self:show() end,
    }
end

function WhatsBuilt:onShowWhatsBuilt()
    self:show()
    return true
end

-- Same entry point the home screen uses for plugin apps.
function WhatsBuilt:launchApp()
    self:show()
end

function WhatsBuilt:gestureData()
    local g = self.ui and self.ui.gestures
    if g and g.data then return g.data end
    return LuaSettings:open(DataStorage:getSettingsDir() .. "/gestures.lua").data
end

local function isOn(item)
    if not item.key then return true end
    if item.default then return G_reader_settings:nilOrTrue(item.key) end
    return G_reader_settings:isTrue(item.key)
end

function WhatsBuilt:automaticItems()
    local items = {}
    for _i, a in ipairs(Shortcuts.AUTOMATIC) do
        table.insert(items, {
            text = a.title,
            mandatory = a.key and (isOn(a) and _("on") or _("off")) or _("always"),
            callback = function()
                if not a.key then
                    UIManager:show(InfoMessage:new{ text = a.title .. "\n\n" .. a.what })
                    return
                end
                if a.default then G_reader_settings:flipNilOrTrue(a.key) else G_reader_settings:flipNilOrFalse(a.key) end
                UIManager:show(InfoMessage:new{
                    text = T(_("%1: %2\n\n%3"), a.title, isOn(a) and _("on") or _("off"), a.what), timeout = 3,
                })
                UIManager:nextTick(function() self:show() end)
            end,
            hold_text = a.title .. "\n\n" .. a.what,
        })
    end
    return items
end

local function details(it)
    local lines = { it.title, "", T(_("Action id: %1"), it.name) }
    if #it.ways > 0 then
        table.insert(lines, "")
        table.insert(lines, _("Runs from:"))
        for _i, w in ipairs(it.ways) do table.insert(lines, "  • " .. w) end
    else
        table.insert(lines, "")
        table.insert(lines, _("No gesture runs it yet: only this list (and Settings > Gestures, where you can give it one)."))
    end
    if not it.runnable then
        table.insert(lines, "")
        table.insert(lines, _("It needs a value, so set it from a gesture or a profile."))
    end
    return table.concat(lines, "\n")
end

function WhatsBuilt:show()
    if self.menu then UIManager:close(self.menu) end
    local groups = Shortcuts.build(Dispatcher:registeredActions(), Shortcuts.gesturesByAction(self:gestureData()))
    local n, hidden, ngroups = Shortcuts.counts(groups)
    local auto = self:automaticItems()
    local top = {
        { text = _("Works by itself (no button)"), mandatory = tostring(#auto), sub_item_table = auto },
    }
    for _i, g in ipairs(groups) do
        local sub = {}
        for _i, it in ipairs(g.items) do
            table.insert(sub, {
                text = it.title,
                mandatory = it.only_here and _("only here") or tostring(#it.ways),
                callback = function()
                    if not it.runnable then
                        UIManager:show(TextViewer:new{ title = it.title, text = details(it) })
                        return
                    end
                    -- close the list first so the action reaches the screen underneath
                    UIManager:nextTick(function() Dispatcher:execute({ [it.name] = true }) end)
                end,
                hold_text = details(it),
            })
        end
        table.insert(top, { text = g.title, mandatory = tostring(#g.items), sub_item_table = sub })
    end
    local menu
    menu = Menu:new{
        title = _("What we built"),
        subtitle = T(_("%1 actions in %2 apps/plugins · %3 with no gesture · tap runs, hold explains"), n, ngroups, hidden),
        item_table = top,
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
        title_bar_fm_style = true,
        onMenuHold = function(_menu, item)
            if item.hold_text then
                UIManager:show(TextViewer:new{ title = item.text, text = item.hold_text })
            end
            return true
        end,
        close_callback = function()
            UIManager:close(menu)
            if self.menu == menu then self.menu = nil end
        end,
    }
    self.menu = menu
    UIManager:show(menu)
end

return WhatsBuilt
