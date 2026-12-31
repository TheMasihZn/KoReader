-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The pointer of the thumb area's stick (apps/kos/thumbinput.lua): moves by a push, clicks by a tap on the back of the phone.

    Pointer.get()               { x, y, visible, source, at } or nil when there was none yet; `at` = clock time in ms
    Pointer.moveTo(x, y, source), Pointer.nudge(dx, dy)
    Pointer.click(count), Pointer.hold()    at its place -> false when no pointer is shown
    Pointer.rect()              what it covers on the screen, or nil

x and y are the program's own pixels, over the whole screen. Where the content is drawn bent (apps/kos/lensview.lua,
between the halves of the keyboard) the pointer is drawn at the bent place, so it slows down there by itself,
and is clicked at the bent place, from which the lens finds x, y again.
Every change goes to apps/kos/pointertrail.lua, which knows where the pointer was while a word was spoken.
]]

local Pointer = { SHOWN = 6 } -- seconds it stays after the last move

local at -- { x, y, visible, source, at }
local changed -- fn(): paint again

local function optional(name)
    local ok, m = pcall(require, name)
    return ok and type(m) == "table" and m or nil
end
local Lens, Trail = optional("apps/kos/lensview"), optional("apps/kos/pointertrail")
local Bend = optional("apps/kos/lens")

local function UI() return require("ui/uimanager") end
local function Screen() return require("device").screen end

function Pointer.onChange(fn) changed = fn end

function Pointer.get() return at and { x = at.x, y = at.y, visible = at.visible, source = at.source, at = at.at } end

-- Where x, y are drawn.
local function drawn()
    if Lens and Lens.toScreen then
        local ok, x, y = pcall(Lens.toScreen, at.x, at.y)
        if ok and x and y then return x, y end
    end
    return at.x, at.y
end

-- Where the pointer is painted: at drawn(), except while it crosses to the other side of a floating keyboard. There
-- drawn() leaps, and the picture glides after it with the speed it had (Lens.glide).
local shown -- { x, y, vx, vy, t, gliding }, px and px per second

local function seconds() local time = require("ui/time") return time.to_us(time.monotonic()) / 1e6 end

local function glide()
    if not (shown and shown.gliding and at and at.visible) then shown = nil return end
    local x, y = drawn()
    local t = seconds()
    local dt = math.min(0.1, t - shown.t)
    shown.t = t
    shown.x, shown.vx = Bend.glide(shown.x, shown.vx, x, dt)
    shown.y, shown.vy = Bend.glide(shown.y, shown.vy, y, dt)
    if math.abs(x - shown.x) + math.abs(y - shown.y) < 1 and math.abs(shown.vx) + math.abs(shown.vy) < 60 then
        shown = { x = x, y = y, vx = 0, vy = 0, t = t }
    else UI():scheduleIn(0.016, glide) end
    if changed then changed() end
end

-- After a move of `way` px: is it seen as one, or did the bent picture leap?
local function follow(way, smooth)
    local x, y = drawn()
    local t = seconds()
    if shown and shown.gliding and smooth then return end
    local before = shown
    shown = { x = x, y = y, vx = 0, vy = 0, t = t }
    if not (before and smooth) then return end
    local dx, dy = x - before.x, y - before.y
    if Bend and Bend.glide and Lens and math.sqrt(dx * dx + dy * dy) > 4 * way + Screen():scaleBySize(24)
        and require("apps/kos/ui/motion").enabled() then
        shown.x, shown.y, shown.vx, shown.vy, shown.gliding = before.x, before.y, before.vx, before.vy, true
        UI():scheduleIn(0.016, glide)
    else
        local dt = math.max(0.004, t - before.t)
        shown.vx, shown.vy = dx / dt, dy / dt
    end
end

local function hide()
    if at and at.visible then
        at.visible = false
        UI():unschedule(glide)
        shown = nil
        if changed then changed() end
    end
end
Pointer.hide = hide

local function stay()
    UI():unschedule(hide)
    UI():scheduleIn(Pointer.SHOWN, hide)
end

function Pointer.moveTo(x, y, source)
    x = math.max(0, math.min(Screen():getWidth() - 1, x))
    y = math.max(0, math.min(Screen():getHeight() - 1, y))
    local same = at and at.x == x and at.y == y
    local way = at and math.sqrt((x - at.x) ^ 2 + (y - at.y) ^ 2) or 0
    if not same then
        local time = require("ui/time")
        at = { x = x, y = y, visible = at and at.visible, source = source, at = math.floor(time.to_ms(time.realtime())) }
        follow(way, source == "stick" and at.visible)
        if Trail and Trail.moved then pcall(Trail.moved, x, y, source) end
    end
    stay()
    if (not same or not at.visible) then
        at.visible = true
        if changed then changed() end
    end
end

-- Where a push of (dx, dy) ends: in steps of a quarter px (the strip above a split keyboard's gap
-- narrows within about 20 px, longer steps overshoot there), each as long as the bent picture allows there (Lens.pace),
-- so the pointer is seen slower where the picture is dense and hardly faster where it is stretched.
local function pushed(dx, dy)
    local x, y = at.x, at.y
    local ok, map = pcall(Lens and Lens.active or error)
    local way = math.sqrt(dx * dx + dy * dy)
    if not (ok and map and Bend and Bend.pace) or way == 0 then return x + dx, y + dy end
    local n = math.ceil(way * 4)
    dx, dy = dx / n, dy / n
    for _ = 1, n do
        local fine, pace = pcall(Bend.pace, map, x, y, dx, dy)
        -- nearly none left: the middle of a floating keyboard, where the place leaps and the picture glides over
        -- (not in the strip: there the picture only runs sideways very fast, 25 times and more at the edges)
        if not fine or pace < 0.05 and map.kind ~= "strip" then pace = 1 end
        x, y = x + dx * pace, y + dy * pace
    end
    return x, y
end

function Pointer.nudge(dx, dy, source)
    if not at then return end
    local x, y = pushed(dx, dy)
    Pointer.moveTo(x, y, source or at.source)
end

local function act(name, count)
    if not at or not at.visible then return false end
    stay()
    local x, y = drawn()
    x, y = math.floor(x), math.floor(y)
    for _ = 1, count or 1 do require("apps/kos/inputlayer")[name](x, y, "pointer") end
    return true
end
function Pointer.click(count) return act("tap", count) end
function Pointer.hold() return act("hold") end

local function size() return math.max(14, Screen():scaleBySize(20)) end

function Pointer.rect()
    if not at or not at.visible then return nil end
    local x, y = drawn()
    if shown and shown.gliding then x, y = shown.x, shown.y end
    local s = size()
    return { x = math.floor(x) - 1, y = math.floor(y) - 1, w = math.floor(s * 0.72) + 3, h = s + 3 }
end

--- An arrow, black with a white edge: seen on anything, also as an outline.
function Pointer.paint(bb)
    local r = Pointer.rect()
    if not r then return end
    local BB = require("ffi/blitbuffer")
    local s = size()
    local edge = math.max(1, math.floor(s / 12))
    local function arrow(x, y, h, color)
        for i = 0, h - 1 do
            local w = math.floor(i < h * 0.72 and i * 0.95 or (h - i) * 0.5) + 1
            bb:paintRect(x, y + i, w, 1, color)
        end
    end
    arrow(r.x, r.y, r.h, BB.COLOR_WHITE)
    arrow(r.x + edge, r.y + edge * 2, r.h - edge * 4, BB.COLOR_BLACK)
end

return Pointer
