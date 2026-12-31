-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What one touch on the thumb area means. Pure Lua: times in ms, places in pixels (apps/kos/thumbinput.lua).

Everything can be reached with one touch, without lifting the finger. The sign is the pause: only where the speed of the
finger falls to zero does the area look for something special; a finger that keeps moving just draws.

    start and move                 a character is drawn; it ends where the finger lifts
    pause on the way               the character so far is taken, if it is a known one, and the next one starts here
    start and stay                 pointing stick: from then on a push away from this place moves the pointer
    pause on a function around it  it is chosen; staying runs it, and again where that makes sense; lifting runs it too
    touch and lift                 a tap, which belongs to what lies below

    local T = ThumbTouch.new(cfg, on, where)
    on(what, ...)      "stroke", points | "pause", points -> true when it was taken | "slot", number or nil
                       "fire", number, again | "stick" | "nudge", dx, dy | "stickEnd" | "tap", x, y | "over"
    where(x, y)        "area", the number of a function, or nil
    T:down(t, x, y) -> true when the touch belongs to the area      T:move(t, x, y)   T:up(t, x, y)   T:cancel()
    T:tick(t)          call it about every 16 ms while the finger is down: a finger that rests sends nothing
]]

local ThumbTouch = {
    PAUSE = 350,      -- ms without movement: the user wants something
    RUN = 450,        -- ms on a function until it runs by itself
    AGAIN = 300,      -- ms between two runs of a function that repeats
    STICK_AGAIN = 1000, -- ms of rest in the middle of a touch until the pointing stick begins
    FOLLOW = 0.06,    -- s, how fast the pointer's speed follows the stick
}
ThumbTouch.__index = ThumbTouch

local sqrt = math.sqrt

--- cfg.rest: how far a resting finger still moves (px). cfg.dead, cfg.reach: see push().
function ThumbTouch.new(cfg, on, where)
    return setmetatable({ cfg = cfg, on = on, where = where }, ThumbTouch)
end

--- How fast the pointer goes for a push of (dx, dy) px: nothing within `dead`, then slow and exact, faster the
-- farther, and never faster than cfg.top px per second, which is reached at `reach`.
function ThumbTouch.push(cfg, dx, dy)
    local d = sqrt(dx * dx + dy * dy)
    if d <= cfg.dead then return 0, 0 end
    local f = math.min(1, (d - cfg.dead) / (cfg.reach - cfg.dead))
    local v = cfg.top * (0.06 * f + 0.94 * f * f)
    return v * dx / d, v * dy / d
end

--- The way and the new speed after dt seconds, on one axis, when the speed v follows g: v' = (g - v) / FOLLOW, solved
-- exactly, so that place and speed are smooth and do not depend on how often the screen is drawn.
function ThumbTouch.follow(v, g, dt)
    local fade = math.exp(-dt / ThumbTouch.FOLLOW)
    return g * dt + (v - g) * ThumbTouch.FOLLOW * (1 - fade), g + (v - g) * fade
end

function ThumbTouch:_go(state)
    self.state = state
    if state == "stick" then self.vx, self.vy = 0, 0 end
end

function ThumbTouch:_enter(slot, t)
    if slot == self.slot then return end
    self.slot, self.slot_at, self.fired = slot, t, nil
    self.on("slot", slot)
end

function ThumbTouch:down(t, x, y)
    local at = self.where(x, y)
    if not at then return false end
    self.x, self.y, self.ax, self.ay, self.rest_at, self.t = x, y, x, y, t, t
    self.points = { { x, y } }
    self.slot, self.asked = nil, nil
    if at == "area" then self:_go("wait") else self:_go("ring") self:_enter(at, t) end
    return true
end

function ThumbTouch:move(t, x, y)
    if not self.state then return end
    self:tick(t) -- what the pause until now meant
    if not self.state then return end
    self.x, self.y = x, y
    local moved = sqrt((x - self.ax) ^ 2 + (y - self.ay) ^ 2) > self.cfg.rest
    if moved then
        self.ax, self.ay, self.rest_at, self.asked = x, y, t, nil
    end
    if self.state == "wait" or self.state == "idle" then
        if moved then self:_go("draw") end
        self.points[#self.points + 1] = { x, y }
    elseif self.state == "draw" then
        self.points[#self.points + 1] = { x, y }
    elseif self.state == "ring" then
        local at = self.where(x, y)
        if at == "area" then
            self:_enter(nil, t)
            self.points = { { x, y } }
            self:_go("idle")
        else
            self:_enter(at, t)
        end
    end
end

function ThumbTouch:tick(t)
    local state = self.state
    if not state then return end
    local rest = t - self.rest_at
    if state == "stick" then
        local gx, gy = ThumbTouch.push(self.cfg, self.x - self.ox, self.y - self.oy)
        local dt = math.min(100, t - self.t) / 1000
        self.t = t
        if gx == 0 and gy == 0 and self.vx ^ 2 + self.vy ^ 2 < 4 then self.vx, self.vy = 0, 0 return end -- at rest
        local dx, dy
        dx, self.vx = ThumbTouch.follow(self.vx, gx, dt)
        dy, self.vy = ThumbTouch.follow(self.vy, gy, dt)
        self.on("nudge", dx, dy)
    elseif state == "ring" then
        if not self.slot or rest < ThumbTouch.RUN then return end
        if not self.fired then
            if t - self.slot_at < ThumbTouch.RUN then return end
            self.fired = t
            self.on("fire", self.slot, false)
        elseif t - self.fired >= ThumbTouch.AGAIN then
            self.fired = t
            self.on("fire", self.slot, true)
        end
    elseif state == "wait" and rest >= ThumbTouch.PAUSE or state == "idle" and rest >= ThumbTouch.STICK_AGAIN then
        self.ox, self.oy, self.t = self.x, self.y, t
        self:_go("stick")
        self.on("stick")
    elseif state == "draw" and rest >= ThumbTouch.PAUSE and not self.asked then
        self.asked = true
        local at = self.where(self.x, self.y)
        if at and at ~= "area" then
            self:_go("ring")
            self:_enter(at, t)
        elseif self.on("pause", self.points) then
            self.points = { { self.x, self.y } }
            self:_go("idle")
        end
    end
end

function ThumbTouch:up(t, x, y)
    if not self.state then return end
    self:move(t, x or self.x, y or self.y)
    local state, slot, fired, points = self.state, self.slot, self.fired, self.points
    self.state, self.slot = nil, nil
    if state == "wait" then self.on("tap", self.x, self.y)
    elseif state == "draw" then self.on("stroke", points)
    elseif state == "stick" then self.on("stickEnd")
    elseif state == "ring" and slot and not fired then self.on("fire", slot, false) end
    if slot then self.on("slot", nil) end
    self.on("over")
end

--- A second or third finger, or a dialog, took the touch away: nothing happens.
function ThumbTouch:cancel()
    if not self.state then return end
    local state, slot = self.state, self.slot
    self.state, self.slot = nil, nil
    if state == "stick" then self.on("stickEnd") end
    if slot then self.on("slot", nil) end
    self.on("over")
end

return ThumbTouch
