--[[--
Modules: what UniOS is made of, from the files in the phone's folder UniOS (apps/kos/modules.lua).
]]
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local Modules = require("apps/kos/modules")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "modules", is_doc_only = false }

local STATES = {
    base = _("in use"), newbase = _("not installed yet"), used = _("in use"), new = _("from the next start"), old = _("kept, older"),
    bad = _("left out"), data = _("in use"), missing = _("missing"),
}
-- what needs masih first
local ORDER = { missing = 1, newbase = 2, bad = 3, new = 4, base = 5, used = 6, data = 7, old = 8 }

function App:init()
    self.ui.menu:registerToMainMenu(self)
end

function App:addToMainMenu(menu_items)
    menu_items.modules = { text = _("Modules"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

local function headline(list)
    if #list == 0 then return _("Modules exist only in the Android app.") end
    local s = Modules.summary(list)
    if #s.missing > 0 then return T(_("Put into the folder UniOS: %1"), table.concat(s.missing, ", ")) end
    if s.base then return T(_("UniOS %1 is in the folder and not installed yet."), s.base.version) end
    if s.new > 0 then return _("New modules are there. Close UniOS and open it again to use them.") end
    if s.bad > 0 then return _("A module was left out, the version before it is used. Tap it to see why.") end
    return _("Everything is there.")
end

local function items(list)
    local place = {}
    for i, m in ipairs(list) do place[m] = i end
    table.sort(list, function(a, b)
        local x, y = ORDER[a.state] or 9, ORDER[b.state] or 9
        if x ~= y then return x < y end
        return place[a] < place[b]
    end)
    local out = {}
    for _i, m in ipairs(list) do
        out[#out + 1] = { text = m.title .. "  " .. m.version, mandatory = STATES[m.state] or m.state, dim = m.state == "old" or nil, callback = function()
            UIManager:show(InfoMessage:new{ text = ("%s  %s\n%s\n\n%s"):format(m.title, m.version, STATES[m.state] or m.state, m.detail) })
        end }
    end
    return out
end

function App:buttons(list, win)
    local s = Modules.summary(list)
    local row = {}
    if s.base then
        row[#row + 1] = { text = T(_("Install UniOS %1"), s.base.version), callback = function() require("apps/kos/openfile").choice("android", s.base.detail).open() end }
    end
    if s.bad > 0 then
        row[#row + 1] = { text = _("Try the left out again"), callback = function()
            Modules.forgive()
            win:refresh()
        end }
    end
    if s.new > 0 then
        row[#row + 1] = { text = _("Close UniOS"), callback = function()
            UIManager:show(ConfirmBox:new{ text = _("Close UniOS now? Open it again, and it uses the new modules."), ok_text = _("Close"), ok_callback = function() UIManager:quit() end })
        end }
    end
    row[#row + 1] = { text = _("Look again"), callback = function() win:refresh() end }
    return { row }
end

function App:launchApp()
    self.window = require("apps/kos/appwindow"):open{
        title = _("Modules"),
        on_close = function() self.window = nil end,
        build = function(win, width)
            local list = Modules.list()
            local head = headline(list)
            return { y = {
                [1] = require("ui/widget/textboxwidget"):new{ text = head, face = require("ui/font"):getFace("smallinfofont"), width = width },
                [2] = { rest = 0.4, function(w, h)
                    return require("ui/widget/menu"):new{ width = w, height = h, no_title = true, is_borderless = true, is_popout = false, item_table = items(list), show_parent = win,
                        onMenuSelect = function(_self, item) item.callback() return true end }
                end },
                [-1] = require("ui/widget/buttontable"):new{ width = width, buttons = self:buttons(list, win), show_parent = win },
            } }
        end,
    }
end

return App
