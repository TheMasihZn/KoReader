-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Settings of the thumb area (apps/kos/thumbinput.lua), and the area inside a window, which can be docked like any other.
]]

local AppWindow = require("apps/kos/appwindow")
local Actions = require("apps/kos/actions")
local ButtonTable = require("ui/widget/buttontable")
local ConfirmBox = require("ui/widget/confirmbox")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local TextBoxWidget = require("ui/widget/textboxwidget")
local ThumbInput = require("apps/kos/thumbinput")
local ThumbRing = require("apps/kos/thumbring")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = require("device").screen

local Thumb = WidgetContainer:extend{ name = "thumbinput", is_doc_only = false }

function Thumb:onDispatcherRegisterActions()
    Dispatcher:registerAction("kos_thumb", { category = "none", event = "ToggleThumbInput", title = _("Thumb input on / off"), general = true })
end

function Thumb:init() self:onDispatcherRegisterActions() end

function Thumb:onToggleThumbInput()
    ThumbInput.setOn(not ThumbInput.isOn())
    return true
end

---------------------------------------------------------------- the area in a window

local Place = Widget:extend{ width = 100, height = 100, win = nil }
function Place:getSize() return Geom:new{ w = self.width, h = self.height } end
function Place:paintTo(_bb, x, y) ThumbInput.inWindow(self.win, { x = x, y = y, w = self.width, h = self.height }) end

function Thumb:openWindow() -- luacheck: ignore 212
    AppWindow:open{
        title = _("Thumb input"),
        build = function(w, width, height) return Place:new{ width = width, height = height, win = w } end,
        on_close = function() ThumbInput.inWindow(nil) end,
    }
    G_reader_settings:makeTrue("kos_thumb_on")
    ThumbInput.changed()
end

---------------------------------------------------------------- the functions around it

function Thumb:showFunctions()
    local win
    win = AppWindow:open{ title = _("Functions around the area"), build = function(w, width)
        local list = ThumbRing.functions()
        local function set(change)
            local copy = {}
            for i, id in ipairs(list) do copy[i] = id end
            change(copy)
            ThumbRing.setFunctions(copy)
            win:refresh()
        end
        local rows = {}
        for i, id in ipairs(list) do
            local a = Actions.get(id)
            rows[i] = {
                { text = a and a.title or id, align = "left", callback = function()
                    Actions.pick(_("What stands here?"), function(b) set(function(c) c[i] = b.id end) end)
                end },
                { text = "▲", width = math.floor(width * 0.14), enabled = i > 1, callback = function()
                    set(function(c) c[i], c[i - 1] = c[i - 1], c[i] end)
                end },
                { text = "✕", width = math.floor(width * 0.14), enabled = #list > 1, callback = function() set(function(c) table.remove(c, i) end) end },
            }
        end
        rows[#rows + 1] = {
            { text = _("Add"), callback = function() Actions.pick(_("Add a function"), function(b) set(function(c) c[#c + 1] = b.id end) end) end },
            { text = _("As at first"), callback = function() ThumbRing.setFunctions(nil) win:refresh() end },
        }
        return ButtonTable:new{ width = width, buttons = rows, show_parent = w }
    end }
end

---------------------------------------------------------------- the app

local HOW = _([[Draw a character of yours to run what it stands for. Pause, and the next one can follow without lifting.
Stay with the thumb where it first touched: the area becomes a pointing stick. Push a little to move the pointer. A tap on the back of the phone, or in the area, clicks.
Slide out to a function around the area and wait, or tap it.
A tap in the area goes to what lies below.]])

function Thumb:launchApp()
    local win
    local function later(fn) return function() fn() win:refresh() end end
    win = AppWindow:open{ title = _("Thumb input"), max_content_dp = 520, build = function(w, width)
        local has = G_reader_settings:has("kos_thumb_areas")
        local rows = {
            { { text = ThumbInput.isOn() and _("Switch off") or _("Switch on"), callback = later(function() self:onToggleThumbInput() end) } },
            { { text = has and _("Draw the area again") or _("Draw the area"), callback = function()
                ThumbInput.setup(function() win:refresh() end)
            end } },
            { { text = _("Characters"), callback = function() ThumbInput.openCharacters() end },
              { text = _("Functions around it"), callback = function() self:showFunctions() end } },
            { { text = _("Open it in a window"), callback = function() self:openWindow() end } },
        }
        local state = Actions.state()
        if state.allowed == "0" then
            rows[#rows + 1] = { { text = _("Allow Android's buttons"), callback = function()
                UIManager:show(ConfirmBox:new{
                    text = _("Back, home, notifications and lock over other Android apps need your permission. Android opens its Accessibility settings: choose UniOS there and switch it on. UniOS doesn't read the screen with it."),
                    ok_text = _("Open settings"), ok_callback = function() Actions.android("allow") end,
                })
            end } }
        end
        local group = VerticalGroup:new{ align = "left" }
        table.insert(group, ButtonTable:new{ width = width, buttons = rows, show_parent = w })
        table.insert(group, TextBoxWidget:new{ text = "\n" .. HOW .. "\n\n" .. T(_("Characters so far: %1"), #ThumbInput.alphabet():list()),
            face = Font:getFace("infofont", 17), width = width - Screen:scaleBySize(16) })
        return group
    end }
end

return Thumb
