-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The colour picker of UniOS, for every place where a colour is chosen (functions/colorPicker.function).

    ColorPicker.open{
        title = "Primary",
        value = "#60cdff",
        changed = function(hex) end,       -- at every change, also while the finger moves
        standard = "#60cdff",              -- optional: a button that goes back to it
        closed = function(hex) end,        -- optional: once, at the end
    }

The field: saturation to the right, brightness upwards. The line below it: the hue, and its end leads to its start. Below: the
colours of the theme. The number is ordinary text, only bold: a tap types it. What the picker shows is the colour itself, without
the gradient that lies under everything else (Painter:pure). Programs with controls write { type = "color" } and need nothing else.
]]

local Style = require("apps/kos/winstyle")
local Theme = require("apps/kos/theme")
local Values = require("apps/kos/ui/values")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local ColorPicker = {}

local GRID = 32 -- places of the field that are computed; the rest lies smoothly between them

local function dp(n) return Style.dp(n) end

--- A picture of w x h pixels, made larger from nx x ny colours. colour(u, v), both 0 … 1, gives { r, g, b }.
local function picture(p, x, y, w, h, nx, ny, colour)
    local Blitbuffer = require("ffi/blitbuffer")
    local small = Blitbuffer.new(nx, ny, Blitbuffer.TYPE_BBRGB32)
    -- As the screen: copying is much faster. On Android copying ignores the mark but setPixel doesn't (ffi/blitbuffer.lua), so none there.
    local inverse = os.getenv("IS_ANDROID") and 0 or p.bb:getInverse()
    small:setInverse(inverse)
    for j = 0, ny - 1 do
        for i = 0, nx - 1 do small:setPixel(i, j, Style.color(colour(i / math.max(1, nx - 1), j / math.max(1, ny - 1)))) end
    end
    local large = require("ui/renderimage"):scaleBlitBuffer(small, w, h, true)
    large:setInverse(inverse)
    p.bb:blitFrom(large, p.x + x, p.y + y, 0, 0, w, h)
    large:free()
    require("apps/kos/ui/sky").pure(p.bb, p.x + x, p.y + y, w, h)
end

--- Where the finger is: a ring, black outside and white inside, so it is seen on every colour.
local function mark(p, x, y, r, rgb)
    p:pure(x - r, y - r, 2 * r, 2 * r, r, { 0, 0, 0 })
    r = r - math.max(1, dp(1))
    p:pure(x - r, y - r, 2 * r, 2 * r, r, { 255, 255, 255 })
    r = r - dp(2)
    p:pure(x - r, y - r, 2 * r, 2 * r, r, rgb)
end

local Panel
local function class()
    if Panel then return Panel end
    Panel = Style.panel():extend{ value = nil, changed = nil }
    local base = Panel.init

    function Panel:init()
        self.before = self.value
        self.h, self.s, self.v = Values.toHsv(self.value)
        -- the colours of the theme, then black, grey and white
        self.known = {}
        for _i, c in ipairs(Theme.COLORS) do self.known[#self.known + 1] = Theme.current().colors[c[1]] end
        for _i, hex in ipairs{ "#000000", "#808080", "#ffffff" } do self.known[#self.known + 1] = hex end
        local w, y = self.width, dp(8)
        self.places = { top = { x = 0, y = y, w = w, h = dp(40) } }
        y = y + dp(48)
        self.places.field = { x = dp(10), y = y, w = w - dp(20), h = dp(150) }
        y = y + dp(166)
        self.places.hue = { x = dp(10), y = y, w = w - dp(20), h = dp(26) }
        y = y + dp(38)
        self.places.known = { x = dp(10), y = y, w = w - dp(20), h = dp(36) }
        self.height = y + dp(44)
        base(self)
        local Screen = require("device").screen
        local range = function() -- a finger that began here may leave it
            return self.active and Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } or self.dimen
        end
        for name, ges in pairs{ Down = "touch", Move = "pan", HoldMove = "hold_pan", Up = "pan_release", HoldUp = "hold_release", Flick = "swipe" } do
            self.ges_events["Pick" .. name] = { GestureRange:new{ ges = ges, range = range } }
        end
    end

    function Panel:repaint() UIManager:setDirty(self.show_parent, "ui", self.dimen) end

    function Panel:set(hex, keep_hsv)
        if hex == self.value then return self:repaint() end -- the mark may have moved all the same
        self.value = hex
        if not keep_hsv then
            local h, s, v = Values.toHsv(hex)
            self.h, self.s, self.v = s > 0 and h or self.h, s, v -- grey has no hue: the one before stays
        end
        self.changed(hex)
        self:repaint()
    end

    function Panel:type()
        local dialog
        local function done()
            local hex = Values.read({ type = "color" }, dialog:getInputText())
            UIManager:close(dialog)
            if hex then self:set(hex) end
        end
        dialog = require("ui/widget/inputdialog"):new{ title = _("Colour, for example #60cdff"), input = self.value, buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Use"), is_enter_default = true, callback = done },
        }} }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end

    function Panel:draw(p)
        local c, P = p.c, self.places
        local rgb = Theme.rgb(self.value)
        -- now and before
        local top, half = P.top, dp(52)
        p:pure(dp(10), top.y, half, top.h, dp(6), rgb)
        p:text(self.value, dp(10) + half + dp(12), top.y, dp(130), c.text, { size = 16, bold = true, middle = top.h })
        p:hit(dp(10) + half, top.y, dp(130), top.h, function() self:type() end)
        if self.before ~= self.value then
            local x = self.width - dp(10) - half
            local tw = p:measure(_("Before"), { size = 13 })
            if x - tw - dp(8) > dp(10) + half + dp(100) then
                p:text(_("Before"), x - tw - dp(8), top.y, tw + 2, c.text2, { size = 13, middle = top.h })
            end
            p:pure(x, top.y, half, top.h, dp(6), Theme.rgb(self.before))
            p:hit(x - tw - dp(8), top.y, half + tw + dp(8), top.h, function() self:set(self.before) end)
        end
        local f = P.field
        picture(p, f.x, f.y, f.w, f.h, GRID, GRID, function(u, v) return Values.fromHsv(self.h, u, 1 - v) end)
        local r = Style.size(11)
        local hue = P.hue
        picture(p, hue.x, hue.y, hue.w, hue.h, 73, 1, function(u) return Values.fromHsv(u * 360, 1, 1) end)
        mark(p, hue.x + math.floor(self.h / 360 * (hue.w - 1)), hue.y + math.floor(hue.h / 2), r, Values.fromHsv(self.h, 1, 1))
        mark(p, f.x + math.floor(self.s * (f.w - 1)), f.y + math.floor((1 - self.v) * (f.h - 1)), r, rgb)
        local k = P.known
        local step = math.floor(k.w / #self.known)
        local size = math.min(dp(30), step - dp(6))
        for i, hex in ipairs(self.known) do
            local x = k.x + (i - 1) * step
            local y = k.y + math.floor((k.h - size) / 2)
            p:round(x, y, size, size, math.floor(size / 2), hex == self.value and c.accent or c.pill)
            local b = hex == self.value and dp(3) or math.max(1, dp(1))
            p:pure(x + b, y + b, size - 2 * b, size - 2 * b, math.floor(size / 2) - b, Theme.rgb(hex))
            p:hit(x, k.y, step, k.h, function() self:set(hex) end)
        end
    end

    local function at(self, pos)
        local x, y = pos.x - self.dimen.x, pos.y - self.dimen.y
        for _i, name in ipairs{ "field", "hue" } do
            local r = self.places[name]
            if y >= r.y - dp(6) and y < r.y + r.h + dp(6) then return name end
        end
        return nil, x, y
    end

    function Panel:pick(pos)
        local r = self.places[self.active]
        local u = (pos.x - self.dimen.x - r.x) / (r.w - 1)
        if self.active == "hue" then self.h = math.max(0, math.min(1, u)) * 360
        else
            self.s = math.max(0, math.min(1, u))
            self.v = 1 - math.max(0, math.min(1, (pos.y - self.dimen.y - r.y) / (r.h - 1)))
        end
        self:set(Values.toHex(self.h, self.s, self.v), true)
        return true
    end

    function Panel:onPickDown(_a, ges)
        self.active = at(self, ges.pos)
        return self.active ~= nil and self:pick(ges.pos) or nil
    end
    function Panel:onPickMove(_a, ges) return self.active and self:pick(ges.pos) or nil end
    Panel.onPickHoldMove = Panel.onPickMove
    function Panel:onPickUp()
        local was = self.active
        self.active = nil
        return was ~= nil or nil
    end
    Panel.onPickHoldUp, Panel.onPickFlick = Panel.onPickUp, Panel.onPickUp
    local tap = Panel.onPanelTap
    function Panel:onPanelTap(a, ges)
        self.active = nil
        if at(self, ges.pos) then return true end -- picked when the finger came down
        return tap(self, a, ges)
    end
    return Panel
end

function ColorPicker.open(o)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog, panel
    local row = {}
    if o.standard then
        row[1] = { text = _("Standard colour"), callback = function() panel:set(o.standard) end }
    end
    row[#row + 1] = { text = _("Done"), callback = function() dialog:onClose() end }
    dialog = ButtonDialog:new{
        title = o.title, title_align = "center", buttons = { row }, shrink_unneeded_width = false, width_factor = nil,
        width = math.min(dp(380), math.floor(require("device").screen:getWidth() * 0.92)),
        tap_close_callback = nil,
    }
    panel = class():new{ width = dialog:getAddedWidgetAvailableWidth(), value = o.value, changed = o.changed or function() end, show_parent = dialog }
    dialog:addWidget(panel)
    local gone = dialog.onCloseWidget
    dialog.onCloseWidget = function(self)
        if o.closed then o.closed(panel.value) end
        if gone then return gone(self) end
    end
    dialog.picker = panel
    UIManager:show(dialog)
    return dialog
end

return ColorPicker
