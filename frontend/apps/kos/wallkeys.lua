-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The keyboard and the touchpad as sheets of the endless table (masih, 2026-12-31: they are programs too, with a layout of their own
at the side, and can be attached to a sheet). They work on the sheet that was touched last (wall:target()).

    keys    UniOS's own keyboard (ui/widget/virtualkeyboard.lua) with all it can do, laid out for the width of the sheet. It types
            into the text field that is open in the program; without one, the letters go to the program as real keys.
    pad     moves a pointer over the program: a tap is a touch there, tap and drag holds it, the right edge is the wheel. Below it
            the person's own shortcut keys (apps/kos/gappad.lua), for the text field that is open.

    WallKeys.layout(kind, w)     { kind, name, w, h } for a new sheet
    WallKeys.open(wall, p, s)    fills the sheet p, whose screen is s
    WallKeys.field(s)            the text field in use in a corridor, as something to type into from outside, or nil
]]

local Device = require("device")
local Geom = require("ui/geometry")
local Event = require("ui/event")
local GapPad = require("apps/kos/gappad")
local Style = require("apps/kos/winstyle")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local _ = require("gettext")

local WallKeys = {}

function WallKeys.layout(kind, w)
    local q = Style.q(1)
    return { kind = kind, name = kind == "keys" and _("Keyboard") or _("Touchpad"), w = w, h = 6 * q }
end

---------------------------------------------------------------- what is typed into

-- The field that is typed in: the last one that has the focus in the window in front.
local function find(widget, seen, depth)
    if type(widget) ~= "table" or seen[widget] or depth > 12 then return end
    seen[widget] = true
    if widget.focused and type(widget.charlist) == "table" and widget.addChars then return widget end
    for i = #widget, 1, -1 do
        local f = find(widget[i], seen, depth + 1)
        if f then return f end
    end
    for _i, name in ipairs{ "content", "_input_widget", "input_field", "focused" } do
        local f = find(rawget(widget, name), seen, depth + 1)
        if f then return f end
    end
end

local function inside(s)
    return s:run(function()
        for i = #UIManager._window_stack, 1, -1 do
            local f = find(UIManager._window_stack[i].widget, {}, 0)
            if f then return f end
            if not UIManager._window_stack[i].widget.toast then return end
        end
    end)
end

local function proxy(s, object)
    return setmetatable({}, {
        __index = function(t, key)
            local v = object[key]
            if key == "parent" and type(v) == "table" then return proxy(s, v) end
            if type(v) ~= "function" then return v end
            return function(self, ...)
                if not s.ended then return s:run(v, self == t and object or self, ...) end
            end
        end,
        __newindex = function(_t, key, value) object[key] = value end,
    })
end

function WallKeys.field(s)
    if s and s.own then return s:typed() end
    local f = s and s.run and inside(s)
    return f and proxy(s, f) or nil
end

--- Stands for whatever is typed into at that moment.
local function anyField(wall)
    local loose = {
        no_word_forms = true,
        addChars = function(_self, text)
            local s = wall:target()
            if s then s:send(Event:new("TextInput", text)) end
        end,
        delChar = function()
            local s = wall:target()
            if s and s.own then s:send(Event:new("KeyPress", { key = "Backspace", modifiers = {} }))
            elseif s then s:key("Backspace") end
        end,
        onCloseKeyboard = function() end,
    }
    local function now()
        local s = wall:target()
        return WallKeys.field(s) or loose
    end
    return setmetatable({}, { __index = function(t, key)
        local on = now()
        local v = on[key]
        if v == nil and on == loose and type(key) == "string" and key:match("^%l+%u%a*$") and not key:match("^char") then return function() end end
        if type(v) ~= "function" then return v end
        return function(self, ...) return v(self == t and on or self, ...) end
    end, __newindex = function(_t, key, value) now()[key] = value end })
end

---------------------------------------------------------------- the touchpad

local Pad = Widget:extend{}

function Pad:getSize() return self.dimen end

function Pad:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local p, q, w, h = Style.painter(bb, x, y), Style.q(1), self.dimen.w, self.dimen.h
    p:rect(0, 0, w, h, p.c.card)
    -- the wheel at the right edge
    for i = 1, math.floor((h - q) / (q / 3)) - 1 do p:rect(w - q + Style.dp(12), math.floor(i * q / 3), q - 2 * Style.dp(12), math.max(1, Style.dp(1)), p.c.pill) end
    self.keys = self.keys or GapPad.keys()
    local n = math.min(#self.keys, math.floor(w / q))
    for i = 1, n do
        local key = self.keys[i]
        local a, size = math.floor((i - 0.5) * w / n), math.floor(q * 0.9)
        local file = key.icon and "resources/icons/mdlight/kos.key." .. key.icon .. ".svg"
        if file and require("libs/libkoreader-lfs").attributes(file, "mode") == "file" then
            Style.paintIcon(bb, file, x + a - math.floor(size / 2), y + h - q + math.floor((q - size) / 2), size)
        else p:text(key.label, math.floor((i - 1) * w / n), h - q, math.floor(w / n), p.c.text, { size = 13, align = "center", middle = q }) end
    end
    self.count = n
end

function Pad:key(i)
    local s = self.wall:target()
    local f = WallKeys.field(s)
    if not f then return end
    if not self.field or self.of ~= s then self.field, self.of = setmetatable({}, GapPad.Field), s end
    self.field.box = f
    for _i, step in ipairs(self.keys[i].steps) do if step ~= "hide" then self.field:run(step) end end
end

function Pad:handleEvent(event)
    if event.handler ~= "onGesture" then return false end
    local ges, wall = event.args[1], self.wall
    local s, p = wall:target()
    if not s or not s.pointer then return true end
    local c = wall.pointer
    if not c or c.id ~= p.id then c = { id = p.id, x = s.w / 2, y = s.h / 2 } wall.pointer = c end
    local name, q = ges.ges, Style.q(1)
    local start = ges.start_pos or ges.pos
    if name == "pan" or name == "hold_pan" then
        local last = self.from or start
        local dx, dy = ges.pos.x - last.x, ges.pos.y - last.y
        self.from = ges.pos
        if start.x > self.dimen.w - q and start.y < self.dimen.h - q then
            self.way = (self.way or 0) + dy
            local steps = math.floor(math.abs(self.way) / (q / 2))
            if steps > 0 then
                s:pointer("wheel", c.x, c.y, self.way > 0 and -steps or steps) -- the finger takes the page with it
                self.way = 0
            end
            return true
        end
        if not self.down and self.tapped and require("ui/time").to_s(require("ui/time").now() - self.tapped) < 0.5 then self.down = true s:pointer("down", c.x, c.y) end
        c.x, c.y = math.max(0, math.min(s.w - 1, c.x + 1.5 * dx)), math.max(0, math.min(s.h - 1, c.y + 1.5 * dy))
        if self.down then s:pointer("move", c.x, c.y) end
        wall:_dirty()
    elseif name == "tap" then
        if ges.pos.y >= self.dimen.h - q then self:key(math.max(1, math.min(self.count, math.ceil(ges.pos.x / self.dimen.w * self.count))))
        else
            self.tapped = require("ui/time").now()
            s:pointer("down", c.x, c.y)
            s:pointer("up", c.x, c.y)
            wall:_dirty()
        end
    elseif name ~= "touch" then
        if self.down then s:pointer("up", c.x, c.y) end
        self.from, self.down, self.way, self.tapped = nil, nil, nil, nil
    end
    return true
end

---------------------------------------------------------------- opened

function WallKeys.open(wall, p, s)
    if p.kind == "pad" then
        s:run(function() UIManager:show(Pad:new{ wall = wall, dimen = Geom:new{ x = 0, y = 0, w = s.w, h = s.h }, covers_fullscreen = true }) end)
        return
    end
    -- Where the keyboard is, is the business of the mother's; this one has the whole of its own screen.
    local KbdPlace = require("apps/kos/kbdplace")
    s.parts = { { KbdPlace, "slot", value = { x = 0, y = 0, w = s.w, h = s.h } }, { KbdPlace, "keyboard" }, { KbdPlace, "last_rect" }, { KbdPlace, "last_gap" },
        { KbdPlace, "last_halves" }, { KbdPlace, "last_seam" } }
    s:run(function()
        local VirtualKeyboard = require("ui/widget/virtualkeyboard")
        local kb = VirtualKeyboard:new{ inputbox = anyField(wall), modal = false, no_stick = true, _computeMetrics = function(self)
            VirtualKeyboard._computeMetrics(self)
            self.room_w, self.room_h = s.w, s.h
            self.scaled_label_size = math.max(self.scaled_label_size or 0, 20)
        end }
        kb.key_events = {}
        s.keyboard = kb
        UIManager:show(kb)
    end)
end

return WallKeys
