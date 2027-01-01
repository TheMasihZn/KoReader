-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The red pointing stick of the keyboard (masih 2026-12-26: one red stick, at the right or left side where the index
finger rests easily; 2027-01-01: it is always there, and the button that closes the keyboard is its neighbour). Beside
a half of a wide split keyboard it is as tall as two keys; everywhere else the two stand in the strip above the keys, or
among the keys of the thumb's area. It works like the red stick of ThinkPad keyboards: push it and the pointer
(apps/kos/pointer.lua) moves, the further, the faster; a tap shows the pointer, and clicks where it is once it is shown.

    KbdStick.side()                  setting keyboard_stick_side, else the side of the hand (right for both)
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
    TAP_MM = 1.3,    -- a finger that taps moves up to this much
}
KbdStick.__index = KbdStick

local function setting(key, default)
    if G_reader_settings == nil then return default end
    local v = G_reader_settings:readSetting(key)
    if v == nil then return default end
    return v
end

function KbdStick.side()
    local side = setting("keyboard_stick_side")
    if side == nil then
        local ok, Focus = pcall(require, "apps/kos/ui/focus")
        side = ok and Focus.hand()
    end
    return side == "left" and "left" or "right"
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

--- pure: the button that closes the keyboard, directly below the stick
function KbdStick.closeRect(stick, half, key_h)
    return { x = stick.x, y = stick.y + stick.h, w = stick.w, h = math.min(key_h, half.y + half.h - stick.y - stick.h) }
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

--- o.dpi; o.pointer (default apps/kos/pointer); o.schedule(s, fn) / o.unschedule(fn) and o.now() (seconds) for tests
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

--- No pointer shown yet: it appears where it was, or in the middle. True when it did.
function KbdStick:show()
    local P = self:_pointer()
    local at = P and P.get()
    if not P or at and at.visible then return false end
    local Screen = not at and require("device").screen
    P.moveTo(at and at.x or math.floor(Screen:getWidth() / 2), at and at.y or math.floor(Screen:getHeight() / 2), "stick")
    return true
end

--- The finger is dx, dy px away from where it came down on the stick.
function KbdStick:push(dx, dy)
    self.push_x, self.push_y = dx, dy
    self:show()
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
    end
    self:_schedule()
end

function KbdStick:release()
    self.pushing = false
    self.push_x, self.push_y, self.rest_x, self.rest_y = 0, 0, 0, 0
    self:_unschedule()
end

--- A tap on the stick shows the pointer; once it is shown, a tap clicks there.
function KbdStick:tap()
    if self:show() then return true end
    local P = self:_pointer()
    return P ~= nil and P.click(1) or false
end

--- pure: is `at` still so near to where the finger came down that it only taps? both { x, y }
function KbdStick.tapped(from, at, dpi)
    local far = KbdStick.TAP_MM / 25.4 * ((dpi and dpi > 0) and dpi or 160)
    return (at[1] - from[1]) ^ 2 + (at[2] - from[2]) ^ 2 <= far * far
end

--- Takes the whole touch that begins where inside(x, y) is true, from its first pixel: a pan is told only after 35 dp, when the
-- finger has long left the stick. Returns a function that ends it.
function KbdStick:hold(inside)
    local pushed -- a tap that trembles is no push
    local function done(points)
        self:release()
        if points and not pushed then self:tap() end
        pushed = nil
    end
    return require("apps/kos/thumbinput").capture{ inside = inside, done = done, cancel = done, move = function(x, y, from)
        pushed = pushed or not KbdStick.tapped(from, { x, y }, self.dpi)
        if pushed then self:push(x - from[1], y - from[2]) end
    end }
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
