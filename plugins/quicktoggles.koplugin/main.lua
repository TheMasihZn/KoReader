--[[--
Quick Toggles: Android notification-shade style visual toggle panel for KOReader OS.

Replaces hunting through nested text-only menus with a grid of pill tiles that show
visual ON/OFF state at a glance (solid dark active pill vs outlined light inactive tile).
Tap to toggle immediately; long-press for a short explanation.
]]

local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local Screen = Device.screen

local QuickTiles = require("tiles")

-- Visual Android Quick Settings pill tile widget
local ToggleTile = InputContainer:extend{
    tile = nil,
    state = nil,
    width = nil,
    height = nil,
    on_tap = nil,
    on_hold = nil,
}

function ToggleTile:init()
    local active = self.state and self.state.active
    local subtitle = (self.state and self.state.subtitle) or ""
    local ok_t, Theme = pcall(require, "apps/kos/theme")
    local theme = ok_t and Theme.default() or {}
    local active_bg = (theme.accent == "gray") and Blitbuffer.COLOR_GRAY or Blitbuffer.COLOR_DARK_GRAY
    local bg = active and active_bg or Blitbuffer.Color8(0xF4)
    local fg = active and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
    local sub_fg = active and Blitbuffer.Color8(0xDD) or Blitbuffer.COLOR_DARK_GRAY
    local border_col = active and Blitbuffer.COLOR_BLACK or Blitbuffer.Color8(0xB8)
    local bw = math.max(1, Screen:scaleBySize(math.min(theme.lineWidth or 2, 3)))
    local radius = Screen:scaleBySize(math.max(theme.cornerRadius or 6, 12))
    local pad = Size.padding.default
    local inner_w = math.max(1, self.width - 2 * pad - 2 * bw)

    local pill_dot = active and "● " or (self.tile.kind == "action" and "▸ " or "○ ")
    local glyph_w = TextWidget:new{
        text = self.tile.glyph or "●",
        face = Font:getFace("cfont", 20),
        bold = true,
        fgcolor = fg,
        bgcolor = bg,
    }
    local title_w = TextWidget:new{
        text = _(self.tile.title),
        face = Font:getFace("cfont", 15),
        bold = active and true or false,
        fgcolor = fg,
        bgcolor = bg,
        max_width = inner_w,
    }
    local sub_w = TextWidget:new{
        text = pill_dot .. _(subtitle),
        face = Font:getFace("smallinfofont", 13),
        fgcolor = sub_fg,
        bgcolor = bg,
        max_width = inner_w,
    }

    local content = VerticalGroup:new{
        align = "center",
        glyph_w,
        VerticalSpan:new{ width = Size.padding.tiny },
        title_w,
        sub_w,
    }

    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self[1] = FrameContainer:new{
        width = self.width,
        height = self.height,
        padding = 0,
        margin = 0,
        bordersize = bw,
        color = border_col,
        background = bg,
        radius = radius,
        CenterContainer:new{
            dimen = Geom:new{
                w = self.width - 2 * bw,
                h = self.height - 2 * bw,
            },
            content,
        },
    }
    self.ges_events = {
        TapToggleTile = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
        HoldToggleTile = { GestureRange:new{ ges = "hold", range = function() return self.dimen end } },
    }
end

function ToggleTile:onTapToggleTile()
    if self.on_tap then self.on_tap(self.tile) end
    return true
end

function ToggleTile:onHoldToggleTile()
    if self.on_hold then self.on_hold(self.tile) end
    return true
end

local QuickToggles = WidgetContainer:extend{
    name = "quicktoggles",
    is_doc_only = false,
}

function QuickToggles:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function QuickToggles:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_quick_toggles", {
        category = "none",
        event = "ShowQuickToggles",
        title = _("Quick toggles (Android style)"),
        general = true,
    })
end

function QuickToggles:addToMainMenu(menu_items)
    menu_items.kos_quick_toggles = {
        text = _("Quick toggles"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

function QuickToggles:onShowQuickToggles()
    self:launchApp()
    return true
end

function QuickToggles:_context(win)
    local ok_dbg, Debugger = pcall(require, "apps/kos/debugger")
    return {
        nilOrTrue = function(k) return G_reader_settings:nilOrTrue(k) end,
        isTrue = function(k) return G_reader_settings:isTrue(k) end,
        read = function(k) return G_reader_settings:readSetting(k) end,
        save = function(k, v) G_reader_settings:saveSetting(k, v) end,
        flipNilOrTrue = function(k) G_reader_settings:flipNilOrTrue(k) end,
        flipNilOrFalse = function(k) G_reader_settings:flipNilOrFalse(k) end,
        wifiOn = function()
            local ok, v = pcall(function() return Device:isWifiEnabled() end)
            return ok and v or false
        end,
        boundsOn = function() return ok_dbg and Debugger.boundsOn() or false end,
        toggleBounds = function()
            if ok_dbg then Debugger.setBounds(not Debugger.boundsOn()) end
        end,
        broadcast = function(ev_name)
            UIManager:broadcastEvent(Event:new(ev_name))
        end,
        openApp = function(app_id)
            if win then win:close() end
            UIManager:nextTick(function()
                UIManager:broadcastEvent(Event:new("KosOpenApp", app_id))
            end)
        end,
    }
end

function QuickToggles:launchApp()
    local win
    local function build(w, width, height)
        local ctx = self:_context(w)
        local pad = Size.padding.default
        local gap = Size.padding.default
        local inner_w = width - 2 * pad
        local cols = QuickTiles.columns(inner_w, Screen:scaleBySize(130))
        local tile_w = math.floor((inner_w - (cols - 1) * gap) / cols)
        local rows_count = math.ceil(#QuickTiles.TILES / cols)

        -- Top quick actions bar (scaling & full settings)
        local top_bar = ButtonTable:new{
            width = inner_w,
            show_parent = w,
            buttons = {{
                { text = _("UI Size: ") .. tostring(G_reader_settings:readSetting("kos_ui_scale") or 100) .. "%",
                  callback = function()
                      local ok_s, Scaling = pcall(require, "apps/kos/scaling")
                      if ok_s then
                          local cur = Scaling.uiPercent()
                          local nxt = cur >= 120 and 85 or (cur + 10)
                          G_reader_settings:saveSetting("kos_ui_scale", nxt ~= 100 and nxt or nil)
                          Scaling.apply(Device)
                          w:refresh()
                      end
                  end },
                { text = _("All Settings"),
                  callback = function()
                      w:close()
                      UIManager:nextTick(function()
                          Dispatcher:execute({ show_menu = true })
                      end)
                  end },
            }},
        }

        local avail_h = height - top_bar:getSize().h - 3 * pad - (rows_count - 1) * gap
        local ideal_tile_h = Screen:scaleBySize(92)
        local tile_h = math.max(Screen:scaleBySize(56), math.min(ideal_tile_h, math.floor(avail_h / math.max(1, rows_count))))

        local grid = VerticalGroup:new{ align = "left" }
        for r = 1, rows_count do
            local row_group = HorizontalGroup:new{ align = "center" }
            for c = 1, cols do
                local idx = (r - 1) * cols + c
                local tile = QuickTiles.TILES[idx]
                if tile then
                    local st = QuickTiles.state(tile, ctx)
                    table.insert(row_group, ToggleTile:new{
                        tile = tile,
                        state = st,
                        width = tile_w,
                        height = tile_h,
                        on_tap = function(t)
                            QuickTiles.toggle(t, ctx)
                            if t.id == "popup_scale" then
                                local ok_s, Scaling = pcall(require, "apps/kos/scaling")
                                if ok_s then Scaling.apply(Device) end
                            end
                            if t.kind ~= "action" then
                                UIManager:nextTick(function() if w then w:refresh() end end)
                            end
                        end,
                        on_hold = function(t)
                            UIManager:show(InfoMessage:new{
                                text = _(t.title) .. "\n\n" .. _(t.help or ""),
                            })
                        end,
                    })
                    if c < cols then
                        table.insert(row_group, HorizontalSpan:new{ width = gap })
                    end
                end
            end
            table.insert(grid, row_group)
            if r < rows_count then
                table.insert(grid, VerticalSpan:new{ width = gap })
            end
        end

        return FrameContainer:new{
            padding = pad,
            margin = 0,
            bordersize = 0,
            VerticalGroup:new{
                align = "left",
                top_bar,
                VerticalSpan:new{ width = gap },
                grid,
            },
        }
    end

    win = AppWindow:open{
        title = _("Quick Toggles"),
        subtitle = _("Tap to toggle · Hold for info"),
        build = build,
    }
    return win
end

return QuickToggles
