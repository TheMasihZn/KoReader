-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The red pointing stick of the split keyboard (masih 2026-12-26: one red stick, at the right or left side where the
index finger rests easily). It sits at the outer side of one half, as tall as two keys, and works like the red
stick of ThinkPad keyboards: push it and the pointer (apps/kos/pointer.lua) moves, the further, the faster; a tap
clicks where the pointer is.

    KbdStick.side()                  "right" (default) or "left": setting keyboard_stick_side
    KbdStick.enabled()               setting keyboard_stick, default on
    KbdStick.rect(half, side, key_h, pad)  where it goes beside a half (screen px)   pure
    KbdStick.speed(dx, dy, dpi)      px/s for a push of dx, dy px from where the finger came down   pure
    KbdStick:new{ dpi = ... }        the live part: :push(dx, dy), :release(), :tap(), :paintTo(bb, rect)

Tested by tools/corridor/kbdstick_test.lua (the pure parts and the push loop with a fake clock).
]]

local KbdStick = {
    DEAD_MM = 0.8,   -- a push smaller than this does nothing (a resting finger)
    GAIN = 12,       -- mm/s of pointer travel for 1 mm of push past the dead zone, before the curve
    POWER = 1.6,     -- the curve: small pushes are slow and exact, big ones fast
    MAX_MM_S = 250,  -- the fastest the pointer goes
    TICK_S = 0.016,  -- how often the pointer moves while the stick is pushed
    WIDTH_MM = 7,    -- the strip it sits in
}
KbdStick.__index = KbdStick

local function setting(key, default)
    if G_reader_settings == nil then return default end
    local v = G_reader_settings:readSetting(key)
    if v == nil then return default end
    return v
end

function KbdStick.side()
    return setting("keyboard_stick_side", "right") == "left" and "left" or "right"
end

function KbdStick.enabled()
    return setting("keyboard_stick", true) ~= false
end

--- pure: how wide the stick's strip is, in px
function KbdStick.width(dpi)
    return math.floor(KbdStick.WIDTH_MM / 25.4 * ((dpi and dpi > 0) and dpi or 160) + 0.5)
end

--- pure: the stick's rectangle at the outer side of `half` (a screen rect): left of the left half, right of the right
-- half, inside it (the half's keys leave that strip free), over the height of two keys at the half's middle.
function KbdStick.rect(half, side, key_h, w)
    local h = math.min(half.h, 2 * key_h)
    local y = half.y + math.floor((half.h - h) / 2)
    local x = side == "left" and half.x or (half.x + half.w - w)
    return { x = x, y = y, w = w, h = h }
end

--- pure: the pointer's speed (px/s, x and y) for a push of dx, dy px on a screen of dpi
function KbdStick.speed(dx, dy, dpi)
    dpi = (dpi and dpi > 0) and dpi or 160
    local d = math.sqrt(dx * dx + dy * dy)
    if d == 0 then return 0, 0 end
    local mm = d / dpi * 25.4 - KbdStick.DEAD_MM
    if mm <= 0 then return 0, 0 end
    local v_mm = math.min(KbdStick.MAX_MM_S, KbdStick.GAIN * mm ^ KbdStick.POWER)
    local v = v_mm / 25.4 * dpi
    return v * dx / d, v * dy / d
end

---------------------------------------------------------------- live

--- o.dpi; o.pointer (default apps/kos/pointer); o.schedule(s, fn) / o.unschedule(fn) and o.now() (seconds) for tests;
-- o.dirty() after each move
function KbdStick:new(o)
    o = setmetatable(o or {}, self)
    o.push_x, o.push_y = 0, 0
    o.rest_x, o.rest_y = 0, 0 -- the parts of a pixel not moved yet
    o._tick = function() o:tick() end
    return o
end

function KbdStick:_pointer()
    if self.pointer then return self.pointer end
    local ok, P = pcall(require, "apps/kos/pointer")
    return ok and P or nil
end

function KbdStick:_now()
    if self.now then return self.now() end
    local time = require("ui/time")
    return time.to_us(time.monotonic()) / 1e6
end

function KbdStick:_schedule()
    if self.schedule then return self.schedule(KbdStick.TICK_S, self._tick) end
    require("ui/uimanager"):scheduleIn(KbdStick.TICK_S, self._tick)
end

function KbdStick:_unschedule()
    if self.unschedule then return self.unschedule(self._tick) end
    require("ui/uimanager"):unschedule(self._tick)
end

--- The finger is dx, dy px away from where it came down on the stick.
function KbdStick:push(dx, dy)
    self.push_x, self.push_y = dx, dy
    local P = self:_pointer()
    if P and not (P.get() and P.get().visible) then -- no pointer shown yet: it appears where it was, or in the middle
        local at = P.get()
        local Screen = not at and require("device").screen
        P.moveTo(at and at.x or math.floor(Screen:getWidth() / 2), at and at.y or math.floor(Screen:getHeight() / 2), "stick")
    end
    if not self.pushing then
        self.pushing = true
        self.last = self:_now()
        self:_schedule()
    end
end

function KbdStick:tick()
    if not self.pushing then return end
    local t = self:_now()
    local dt = math.min(0.1, math.max(0, t - (self.last or t)))
    self.last = t
    local vx, vy = KbdStick.speed(self.push_x, self.push_y, self.dpi)
    local mx, my = vx * dt + self.rest_x, vy * dt + self.rest_y
    local ix, iy = math.floor(mx + 0.5), math.floor(my + 0.5)
    self.rest_x, self.rest_y = mx - ix, my - iy
    if ix ~= 0 or iy ~= 0 then
        local P = self:_pointer()
        if P then P.nudge(ix, iy, "stick") end
        if self.dirty then self.dirty() end
    end
    self:_schedule()
end

function KbdStick:release()
    self.pushing = false
    self.push_x, self.push_y, self.rest_x, self.rest_y = 0, 0, 0, 0
    self:_unschedule()
end

--- A tap on the stick clicks where the pointer is. false when no pointer is shown.
function KbdStick:tap()
    local P = self:_pointer()
    return P ~= nil and P.click(1) or false
end

--- The red stick: a round red cap on a light strip.
function KbdStick.paintTo(bb, rect)
    local Blitbuffer = require("ffi/blitbuffer")
    local cx, cy = rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)
    local r = math.max(4, math.floor(math.min(rect.w, rect.h) * 0.32))
    local ok, Device = pcall(require, "device")
    local color = ok and Device.screen and Device.screen.isColorEnabled and Device.screen:isColorEnabled()
    local red = color and Blitbuffer.ColorRGB32(0xD0, 0x1E, 0x1E, 0xFF) or Blitbuffer.COLOR_BLACK -- e-ink: black
    if bb.paintCircle then
        bb:paintCircle(cx, cy, r, red)
    else
        bb:paintRect(cx - r, cy - r, 2 * r, 2 * r, red)
    end
end

return KbdStick
