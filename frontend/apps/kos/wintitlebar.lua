-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The Windows 11 style title bar of every app window: the app's icon and name on the left, then
minimize, maximize (or restore) and close on the right. Home stays at the far left.
A button whose callback is nil is left out. Dragging the bar is not handled here.
The bar stands at the bottom of the window, where the thumb is, or at the top: setting kos_win_controls
("bottom", the default, or "top"). WinTitleBar.atBottom() tells the window where to put it.

    local bar = WinTitleBar:new{
        width = 800, title = "Gemma", subtitle = nil, show_parent = window,
        home = true, on_home = fn, on_home_hold = fn,
        on_minimize = fn, on_maximize = fn, on_close = fn,
        on_float = fn, floating = false,    -- one tap: pop the window out; while floating, dock it (its icon says which)
        on_split = fn, split = false,       -- beside the others
        on_swap = fn, on_rotate = fn,       -- two windows change places; side by side or one above the other
        on_opacity = fn, on_pair = fn,      -- see through it; save two apps that open together
        on_apps = fn,                       -- UniOS's programs, to bring another one in (apps/kos/appdrawer.lua)
        on_full = fn, full = false,         -- the whole screen with a blueprint (apps/kos/blueprint.lua), and back
        on_zoomout = fn, on_zoomin = fn, on_zoomfit = fn, -- there: smaller, larger, 100 % in its place
        maximized = false,          -- which icon the middle button shows
        on_menu = fn, on_menu_hold = fn, menu_icon = "kos.win.menu",   -- optional button at the far left
        fixed = true,               -- the window can't be dragged: no grip
        app = win.kos_app,          -- optional; default: the app of show_parent
    }
    bar:getHeight(); bar:setTitle(t); bar:setSubTitle(t)

Where Android's camera strip shows these buttons for a window (apps/kos/androidbars.lua), the bar leaves them out:
    WinTitleBar.caption_elsewhere = function(show_parent) return true end

It has the same few methods AppWindow used from KOReader's TitleBar, so nothing else changes.
]]

local Quantum = require("apps/kos/ui/quantum")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local Style = require("apps/kos/winstyle")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

--- The small app icon in front of the title.
local AppIcon = Widget:extend{ app = nil, size = 0 }
function AppIcon:getSize() return Geom:new{ w = self.size, h = self.size } end
function AppIcon:paintTo(bb, x, y)
    local file, colour = Style.appIcon(self.app)
    Style.paintIcon(bb, file, x, y, self.size, colour)
end

local WinTitleBar = WidgetContainer:extend{
    width = 0,
    title = "",
    subtitle = nil,
    home = false,
    maximized = false,
    show_parent = nil,
}

local BUTTON_DP = 40  -- one caption button is one cell of the grid (apps/kos/ui/grid.lua)
local ICON_DP = 24

function WinTitleBar.atBottom()
    return G_reader_settings:readSetting("kos_win_controls") ~= "top"
end

local function barHeight() return Quantum.rows(1) end

--- The height any of these bars has now, for layouts that need it before the bar exists.
function WinTitleBar.heightFor() return barHeight() end

function WinTitleBar:init()
    self.bottom = WinTitleBar.atBottom()
    self.bar_h = barHeight()
    self:_build()
end

--- `over`: pixels at its right that a finger hits too, up to the window's edge.
function WinTitleBar:_button(icon, callback, hold, size_dp, over, active)
    local size = Quantum.size(size_dp or ICON_DP)
    local w = Quantum.rows(1)
    local opts = {
        icon = icon,
        width = size,
        height = size,
        padding = 0,
        padding_left = math.floor((w - size) / 2),
        padding_right = w - size - math.floor((w - size) / 2) + (over or 0),
        padding_top = math.floor((self.bar_h - size) / 2),
        padding_bottom = self.bar_h - size - math.floor((self.bar_h - size) / 2),
        allow_flash = false,
        callback = callback,
        hold_callback = hold,
        show_parent = self.show_parent or self,
        danger = icon == "kos.win.close",
        active = active,
    }
    return Style.captionButton(opts)
end

function WinTitleBar:_build()
    local button_w, pad = Quantum.rows(1), Style.inset()
    local full_w = self.width
    self.width = require("apps/kos/ui/grid").down(full_w) -- what is left over whole cells stays free at the right side
    local row = HorizontalGroup:new{ align = "center" }
    local left_w = 0
    if self.on_menu then
        self.left_button = self:_button(self.menu_icon or "kos.win.menu", self.on_menu, self.on_menu_hold)
        self.left_button.image.dimen = self.left_button.dimen -- where menus that belong to it open
        table.insert(row, self.left_button)
        left_w = left_w + button_w
    end
    if self.home then
        table.insert(row, self:_button("home", self.on_home, self.on_home_hold, 24))
        left_w = left_w + button_w
    end
    -- a button without a callback is left out, and the title gets its space
    local right = {}
    local elsewhere = WinTitleBar.caption_elsewhere
    if self.bottom or not (elsewhere and elsewhere(self.show_parent)) then
        local has = {}
        for _, name in ipairs(Style.CAPTION) do has[name] = self["on_" .. name] ~= nil end
        local dp100 = Screen:scaleBySize(100)
        local names = Style.captionPlan(math.floor((self.width - left_w) * 100 / dp100), has)
        for i, name in ipairs(names) do
            local icon = name == "maximize" and self.maximized and "restore" or name
            if name == "float" and self.floating then icon = "dock" end -- the same button puts the window back
            icon = Style.CAPTION_ICON[icon] or icon
            if name == "full" and self.full then icon = "unfull" end
            local active = name == "split" and self.split
            right[#right + 1] = self:_button("kos.win." .. icon, self["on_" .. name], nil, nil, i == #names and full_w - self.width, active)
        end
    end
    self.buttons = { self.left_button }
    for _, b in ipairs(right) do self.buttons[#self.buttons + 1] = b end
    local right_w = #right * button_w

    -- a window learns its app just after its first layout; until then it is the one being launched
    local parent = self.show_parent
    local app = self.app or (parent and (parent.kos_app
        or parent.in_switcher ~= false and not parent.desk and require("apps/kos/windows").launching_app)) -- desk: it is in the list already
    if self.on_zoomfit and self.width - left_w - right_w < Screen:scaleBySize(100) then app = nil end -- the percent needs the room
    local title_face = Font:getFace("cfont", self.subtitle and self.subtitle ~= "" and 14 or 16)
    local app_size, app_gap = Style.beside(title_face)
    local app_w = app and app_size + app_gap or 0
    local title_w = math.max(0, self.width - left_w - right_w)
    local text_w = math.max(1, title_w - 2 * pad - app_w)

    -- how much wider the bar would have to be to show its text as it is (a window that has no size yet asks for it)
    self.missing = 0
    local function need(text, face)
        local t = TextWidget:new{ text = text, face = face, padding = 0 }
        self.missing = math.max(self.missing, t:getSize().w - text_w)
        t:free()
    end
    need(self.title or "", title_face)
    if self.subtitle and self.subtitle ~= "" then need(self.subtitle, Font:getFace("cfont", 11)) end

    local lines = VerticalGroup:new{ align = "left" }
    local name = Style.fit{
        text = self.title or "",
        face = title_face,
        max_width = text_w,
        padding = 0,
    }
    if app and text_w < 3 * app_size and name:isTruncated() then -- a letter and dots say less than the icon alone
        name:free()
        name = TextWidget:new{ text = "", face = title_face, padding = 0 }
    end
    table.insert(lines, name)
    if self.subtitle and self.subtitle ~= "" then
        -- "a · b · c" loses whole parts at its end, never half a word
        local text, face = self.subtitle, Font:getFace("cfont", 11)
        while true do
            local t = TextWidget:new{ text = text, face = face, padding = 0 }
            local w = t:getSize().w
            t:free()
            local shorter = w * 0.8 > text_w and text:match("^(.+) · ")
            if not shorter then break end
            text = shorter
        end
        table.insert(lines, Style.fit{
            text = text,
            face = face,
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
            max_width = text_w,
            padding = 0,
        })
    end
    local caption = HorizontalGroup:new{ align = "center" }
    if app then
        table.insert(caption, AppIcon:new{ app = app, size = app_size })
        table.insert(caption, HorizontalSpan:new{ width = app_gap })
    end
    table.insert(caption, lines)
    table.insert(row, LeftContainer:new{
        dimen = Geom:new{ w = title_w, h = self.bar_h },
        FrameContainer:new{ bordersize = 0, margin = 0, padding = 0, padding_left = pad, caption },
    })
    for _, b in ipairs(right) do table.insert(row, b) end

    local line = LineWidget:new{
        dimen = Geom:new{ w = self.width, h = Size.line.medium },
        background = Blitbuffer.Color8(0xE0),
    }
    line.overlap_offset = { 0, self.bottom and 0 or self.bar_h - Size.line.medium } -- on the row's edge: the bar is one quantum high with it
    self[1] = require("ui/widget/overlapgroup"):new{ dimen = Geom:new{ w = full_w, h = self.bar_h }, row, line }
    -- the grip: a short bar in the free part, which says that the window can be dragged by it
    local used = left_w + pad + app_w + lines:getSize().w + pad
    local free = self.width - right_w - used
    local grip = Quantum.scale(36)
    self.grip = self.bottom and not self.fixed and free >= grip + 2 * pad and { x = used + math.floor((free - grip) / 2), w = grip } or nil
    if self.grip and require("ui/bidi").mirroredUILayout() then self.grip.x = self.width - self.grip.x - grip end
    self.width = full_w
    line.dimen.w = full_w
    self.dimen = Geom:new{ w = full_w, h = self.bar_h }
end

function WinTitleBar:paintTo(bb, x, y)
    WidgetContainer.paintTo(self, bb, x, y)
    local g = self.grip
    if g then
        local h = Quantum.scale(4)
        require("apps/kos/material").paintRoundedRect(bb, x + g.x, y + math.floor((self.dimen.h - h) / 2), g.w, h,
            math.floor(h / 2), Style.color(Style.palette(Style.dark()).pill))
    end
end

function WinTitleBar:getHeight()
    return self.bar_h
end

function WinTitleBar:getSize()
    return self.dimen
end

function WinTitleBar:setTitle(title, no_refresh)
    self.title = title
    self:_build()
    if not no_refresh then UIManager:setDirty(self.show_parent or self, "ui", self.dimen) end
end

function WinTitleBar:setSubTitle(subtitle, no_refresh)
    self.subtitle = subtitle
    self:_build()
    if not no_refresh then UIManager:setDirty(self.show_parent or self, "ui", self.dimen) end
end

return WinTitleBar
