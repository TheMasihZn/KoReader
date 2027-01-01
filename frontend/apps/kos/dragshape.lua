-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One shape that follows the finger, for everything that is dragged.

The idea is masih's, from the card game Dirty7J: there one floating card is always loaded and hidden. A touch gives it
the touched card's picture and place, the real card disappears under it, and from then on only the floating card moves.

Here the shape becomes a window, the place where a window would land, a resize outline or a divider. While it moves, no
window is painted. It only knows the newest place: whatever arrived while a frame was being drawn is skipped, so the
shape jumps straight to the finger and never plays a queue of old places. Only between the finger and a landing place it
glides, by a formula of the time that has passed, so late frames don't slow it down (not on e-ink).

    DragShape.grab(rect)          a drag starts; `rect` (or nil) is on the screen now and becomes the shape's picture
    DragShape.to(rect, style)     where the shape belongs; styles: "window", "place", "outline", "bar"
    DragShape.ready()             true once the picture covers the window: the window itself can be left out
    DragShape.finish()            the drag is over

Two ways to draw it, chosen by itself:
* Android with a launcher that has DragLayer.kt: a hidden view above everything. Moving it redraws nothing of UniOS.
* everywhere else: straight on the screen buffer. What the shape uncovers comes back from a copy of the screen.
On e-ink the shape is an outline on a coarse grid, and only its edges are refreshed. Their faint shadows stay as the
trace of the movement, no clean pixels are touched to wipe them, and one refresh cleans everything after the drag.

S Pen mode (setting kos_spen_mode, off until the user turns it on): the pen leaves a trail while it moves. The trail is
drawn into that same copy of the screen, so it appears where the shape has moved away, without painting anything twice.
Android tells pen and finger apart; elsewhere every touch counts as the pen while the mode is on.

The functions under "pure" are tested by tests/kos/dragshapetest.lua. How it works in words: functions/dragShape.function.
]]

local DragShape = {
    GAP_MS = 2,        -- after a frame, this long for the touches that came in while it was drawn
    EINK_FRAME_MS = 100, -- an e-ink panel needs about this long for its fastest update
    EINK_GRID = 8,
    SLOW_MS = 33,      -- slower than this three times in a row: go on with an outline
    GLIDE = 30,        -- how quickly the shape glides to a landing place: 1/30 s is the spring's time (Lens.glide)
    GLIDE_FRAME_MS = 8, -- no display shows more than 120 pictures a second
    MAX_POINTS = 4000,
}

---------------------------------------------------------------- pure

local floor, max, min = math.floor, math.max, math.min

--- The parts of `old` that `new` doesn't cover: at most four rectangles that don't overlap.
function DragShape.exposed(old, new)
    local out = {}
    local function add(x, y, w, h) if w > 0 and h > 0 then out[#out + 1] = { x = x, y = y, w = w, h = h } end end
    local x1, y1 = max(old.x, new.x), max(old.y, new.y)
    local x2, y2 = min(old.x + old.w, new.x + new.w), min(old.y + old.h, new.y + new.h)
    if x1 >= x2 or y1 >= y2 then add(old.x, old.y, old.w, old.h) return out end
    add(old.x, old.y, old.w, y1 - old.y)
    add(old.x, y2, old.w, old.y + old.h - y2)
    add(old.x, y1, x1 - old.x, y2 - y1)
    add(x2, y1, old.x + old.w - x2, y2 - y1)
    return out
end

function DragShape.union(a, b)
    if not a or not b then return a or b end
    local x, y = min(a.x, b.x), min(a.y, b.y)
    return { x = x, y = y, w = max(a.x + a.w, b.x + b.w) - x, h = max(a.y + a.h, b.y + b.h) - y }
end

--- The four edges of an outline: top, bottom, left, right.
function DragShape.edges(r, t)
    t = min(t, floor(r.w / 2), floor(r.h / 2))
    return { { x = r.x, y = r.y, w = r.w, h = t }, { x = r.x, y = r.y + r.h - t, w = r.w, h = t },
        { x = r.x, y = r.y + t, w = t, h = r.h - 2 * t }, { x = r.x + r.w - t, y = r.y + t, w = t, h = r.h - 2 * t } }
end

--- What an e-ink panel must refresh when an outline moves: each edge with its old place, in one piece when that adds
-- few pixels, else in two. The clean pixels inside the outline stay out of it.
function DragShape.edgeUpdates(old, new, t)
    if not old then return DragShape.edges(new, t) end
    local a, b, out = DragShape.edges(old, t), DragShape.edges(new, t), {}
    for i = 1, 4 do
        local u = DragShape.union(a[i], b[i])
        if u.w * u.h <= 4 * (a[i].w * a[i].h + b[i].w * b[i].h) then out[#out + 1] = u
        else out[#out + 1] = a[i] out[#out + 1] = b[i] end
    end
    return out
end

--- How long to wait before the next frame. Times in ms; `started` and `ended` are the last frame's.
function DragShape.wait(now, started, ended, frame, gap)
    if not started then return 0 end
    return max(0, started + frame - now, ended + gap - now)
end

--- `r` cut to the screen, or nil when nothing of it is on the screen.
function DragShape.clip(r, w, h)
    local x1, y1 = max(0, floor(r.x)), max(0, floor(r.y))
    local x2, y2 = min(w, floor(r.x + r.w)), min(h, floor(r.y + r.h))
    if x2 <= x1 or y2 <= y1 then return nil end
    return { x = x1, y = y1, w = x2 - x1, h = y2 - y1 }
end

--- One step of the shape as text for the launcher: "style;x,y,w,h;x,y,x,y,…" (new points of the trail).
function DragShape.message(style, r, points, from)
    local p = {}
    for i = from or 1, #points do p[#p + 1] = floor(points[i][1]) .. "," .. floor(points[i][2]) end
    return (r and style or "none") .. ";" .. (r and table.concat({ floor(r.x), floor(r.y), floor(r.w), floor(r.h) }, ",") or "")
        .. ";" .. table.concat(p, ",")
end

---------------------------------------------------------------- on the device

local s            -- the drag that is going on, or nil
local launcher     -- launcher(name, text or nil): calls the Android launcher; nil without DragLayer.kt
local scene_kept, picture_kept -- buffers, kept between drags
local wrapped
DragShape.stats = { touches = 0, frames = 0, ms = 0 }

local function UI() return require("ui/uimanager") end
local function Dev() return require("device") end
local function now() local time = require("ui/time") return time.to_us(time.monotonic()) / 1000 end
local function px(n) return Dev().screen:scaleBySize(n) end

--- Called by the Android device at start. A launcher without the view answers nothing.
function DragShape.attach(call)
    launcher = call("dragReady") and call or nil
end

function DragShape.active() return s ~= nil end

--- Where the shape is on the screen now, or nil.
function DragShape.rect() return s and s.shown end

--- The points of the trail of this drag, every touch of it: { { x, y }, … }.
function DragShape.trail() return s and s.points or {} end

function DragShape.penMode() return G_reader_settings:isTrue("kos_spen_mode") end

local function buffer(kept, w, h, like)
    local BB = require("ffi/blitbuffer")
    if kept and (kept:getWidth() ~= w or kept:getHeight() ~= h or kept:getType() ~= like:getType()) then
        kept:free()
        kept = nil
    end
    return kept or BB.new(w, h, like:getType())
end

-- Android's own windows (IntelliJ) lie above our screen: they leave the shape's place free.
local function overNative(r)
    local N = package.loaded["apps/kos/nativewindow"]
    if N and N.over then N.over(r and require("ui/geometry"):new{ x = r.x, y = r.y, w = r.w, h = r.h } or nil) end
end

---- gliding

-- Under the finger the shape is exactly where the finger is. When it leaves it for a landing place, comes back, or goes
-- from one landing place to another, it keeps the place and the speed it has: what is drawn is the wanted place plus
-- `s.off`, a distance that a critically damped spring brings to nothing (Lens.glide).
local SIDES = { "x", "y", "w", "h" }

local finger -- { x, y, at, vx, vy }: the finger's speed in pixels a second, from the touches

local function follow(x, y)
    local t = now()
    if not finger or t - finger.at > 60 then finger = { x = x, y = y, at = t, vx = 0, vy = 0 } return end
    local dt = t - finger.at
    if dt < 8 then return end -- touches that waited come in one go
    finger = { x = x, y = y, at = t, vx = (x - finger.x) * 1000 / dt, vy = (y - finger.y) * 1000 / dt }
end

local function speedOf(style)
    if style == "place" or not finger or now() - finger.at > 60 then return { x = 0, y = 0, w = 0, h = 0 } end
    return { x = finger.vx, y = finger.vy, w = 0, h = 0 }
end

-- The wanted place changes from one to another at once: the difference goes into `s.off`.
local function leap(old, old_style, new, new_style)
    local a, b = speedOf(old_style), speedOf(new_style)
    local off = s.off or { at = now() }
    for _, k in ipairs(SIDES) do
        local o = off[k] or { 0, 0 }
        off[k] = { o[1] + old[k] - new[k], o[2] + a[k] - b[k] }
    end
    s.off = off
end

-- Where the shape is drawn now, and as what.
local function placeNow()
    local want, off = s.want, s.off
    if not (want and off) then s.off = nil return want, s.style end
    local t = now()
    local dt = (t - off.at) / 1000
    off.at = t
    local glide, still, r = require("apps/kos/lens").glide, true, {}
    for _, k in ipairs(SIDES) do
        local o = off[k]
        o[1], o[2] = glide(o[1], o[2], 0, dt, DragShape.GLIDE)
        if math.abs(o[1]) >= 0.5 or math.abs(o[2]) >= 20 then still = false end
        r[k] = floor(want[k] + o[1] + 0.5)
    end
    if still then s.off = nil return want, s.style end
    r.w, r.h = max(1, r.w), max(1, r.h)
    -- the picture has one size only
    return r, s.style == "window" and (r.w ~= want.w or r.h ~= want.h) and "place" or s.style
end

---- drawing on the screen buffer

-- The stand-in in UIManager's stack: whenever something below is painted, the shape is painted again on top of it.
local layer = { name = "DragShape", toast = true, invisible = false }
-- For apps/kos/ui/own.lua: a copy of the whole screen is kept and put back.
function layer.keeps() return s and not s.view or nil end
function layer:handleEvent() return false end
function layer:paintTo(bb) -- luacheck: ignore 212
    if not s or s.view then return end
    scene_kept = buffer(scene_kept, bb:getWidth(), bb:getHeight(), bb)
    scene_kept:blitFrom(bb, 0, 0, 0, 0, bb:getWidth(), bb:getHeight())
    s.scene = scene_kept
    if s.shown then DragShape._paint(bb, s.shown, s.shown_style) end
end

local function copyBack(bb, r)
    r = DragShape.clip(r, bb:getWidth(), bb:getHeight())
    if r then bb:blitFrom(s.scene, r.x, r.y, r.x, r.y, r.w, r.h) end
end

function DragShape._paint(bb, r, style)
    local BB = require("ffi/blitbuffer")
    local t = s.thick
    if style == "window" and s.picture and s.picture:getWidth() == r.w and s.picture:getHeight() == r.h then
        local c = DragShape.clip(r, bb:getWidth(), bb:getHeight())
        if c then bb:blitFrom(s.picture, c.x, c.y, c.x - r.x, c.y - r.y, c.w, c.h) end
        return
    end
    if style == "bar" then
        bb:paintRect(r.x, r.y, r.w, r.h, BB.COLOR_DARK_GRAY)
        return
    end
    if style == "place" and not s.eink then bb:lightenRect(r.x, r.y, r.w, r.h, 0.5) end
    for _, e in ipairs(DragShape.edges(r, t)) do bb:paintRect(e.x, e.y, e.w, e.h, BB.COLOR_BLACK) end
end

-- Draws the new part of the trail into the copy of the screen. Returns the rectangle it touched.
local function paintTrail()
    local BB = require("ffi/blitbuffer")
    local t, box = s.pen_width, nil
    local half = floor(t / 2)
    for i = max(2, s.drawn + 1), #s.points do
        local a, b = s.points[i - 1], s.points[i]
        local n = max(1, math.ceil(max(math.abs(b[1] - a[1]), math.abs(b[2] - a[2])) / max(1, half)))
        for k = 0, n do
            s.scene:paintRect(floor(a[1] + (b[1] - a[1]) * k / n) - half, floor(a[2] + (b[2] - a[2]) * k / n) - half,
                t, t, BB.COLOR_DARK_GRAY)
        end
        box = DragShape.union(box, { x = floor(min(a[1], b[1])) - t, y = floor(min(a[2], b[2])) - t,
            w = math.ceil(math.abs(a[1] - b[1])) + 2 * t, h = math.ceil(math.abs(a[2] - b[2])) + 2 * t })
    end
    s.drawn = #s.points
    return box
end

local function refresh(r)
    local Screen = Dev().screen
    r = DragShape.clip(r, Screen:getWidth(), Screen:getHeight())
    if r then Screen:refreshFast(r.x, r.y, r.w, r.h) end
end

local function drawOnScreen()
    local bb = Dev().screen.bb
    local old, new, style = s.shown, placeNow()
    local trail = paintTrail()
    if trail then copyBack(bb, trail) end
    if s.eink and style ~= "bar" and s.shown_style ~= "bar" and new then
        if old then for _, e in ipairs(DragShape.edges(old, s.thick)) do copyBack(bb, e) end end
        DragShape._paint(bb, new, style)
        for _, e in ipairs(DragShape.edgeUpdates(old, new, s.thick)) do refresh(e) end
        if trail then refresh(trail) end
    else
        if old then
            for _, e in ipairs(new and DragShape.exposed(old, new) or { old }) do copyBack(bb, e) end
        end
        if new then
            if style ~= "window" or not s.picture then copyBack(bb, new) end
            DragShape._paint(bb, new, style)
        end
        local all = DragShape.union(DragShape.union(old, new), trail)
        if all then refresh(all) end
    end
    s.shown, s.shown_style = new, style
    s.touched = DragShape.union(DragShape.union(s.touched, new), trail)
end

---- frames

local plan

local function frame()
    if not s then return end
    s.planned = false
    if not s.view and not s.scene then -- the copy of the screen is made by the next repaint
        s.planned = true
        UI():scheduleIn(0.002, frame)
        return
    end
    local started = now()
    if s.view then
        local place, style = placeNow()
        launcher("dragShape", DragShape.message(style, place, s.points, s.drawn + 1))
        s.drawn = #s.points
        s.shown, s.shown_style = place, style
    else
        drawOnScreen()
    end
    if s.shown then overNative(s.shown) end
    local ended = now()
    s.started, s.ended = started, ended
    DragShape.stats.frames = DragShape.stats.frames + 1
    DragShape.stats.ms = DragShape.stats.ms + ended - started
    if s.shown_style == "window" then -- only the picture can be replaced by something quicker
        s.slow = ended - started > DragShape.SLOW_MS and s.slow + 1 or 0
    end
    if s.slow >= 3 and not s.view then s.simple = true end
    if s.off then plan() end
end

function plan()
    if s.planned then return end
    s.planned = true
    local every = s.eink and DragShape.EINK_FRAME_MS or s.off and DragShape.GLIDE_FRAME_MS or 0
    local wait = DragShape.wait(now(), s.started, s.ended or 0, every, DragShape.GAP_MS)
    if wait <= 0 then UI():nextTick(frame) else UI():scheduleIn(wait / 1000, frame) end
end

-- Before windows are painted the shape is taken off the buffer (not off the screen), so that its pixels stay out of
-- the new copy. `layer` puts it back in the same repaint: nothing flickers.
local function wrapRepaint()
    if wrapped then return end
    wrapped = true
    local um = UI()
    local repaint = um._repaint
    um._repaint = function(self, ...)
        require("apps/kos/ui/own").settle(self)
        if s and not s.view and next(self._dirty) then
            if s.scene and s.shown then copyBack(Dev().screen.bb, s.shown) end
            self._dirty[layer] = true
        end
        return repaint(self, ...)
    end
end

local function begin()
    local D = Dev()
    s = { points = {}, drawn = 0, slow = 0, eink = D:hasEinkScreen(), thick = max(2, px(3)), pen_width = max(2, px(3)) }
    s.view = launcher ~= nil and not s.eink
    DragShape.stats = { touches = 0, frames = 0, ms = 0 }
end

local function showLayer()
    if s.view or s.layer then return end
    s.layer = true
    wrapRepaint()
    -- nothing of the screen changes yet: the smallest refresh there is
    UI():show(layer, "fast", require("ui/geometry"):new{ x = 0, y = 0, w = 1, h = 1 })
end

-- Does UniOS's keyboard, or what it bends aside (lensview.lua), lie on this place? The screen has no whole picture then.
local function underKeyboard(r)
    local place, lens = package.loaded["apps/kos/kbdplace"], package.loaded["apps/kos/lensview"]
    local keyboard = place and place.keyboard
    if not (keyboard and keyboard.visible) then return false end
    local map = lens and lens.active()
    for _, k in pairs{ keys = keyboard.placement_rect, bent = map and map.bounds } do
        if r.x < k.x + k.w and k.x < r.x + r.w and r.y < k.y + k.h and k.y < r.y + r.h then return true end
    end
    return false
end

--- A drag starts. `rect`: the window on the screen that the shape takes over, or nil.
function DragShape.grab(rect)
    local um = UI()
    if next(um._dirty) then um:forceRePaint() end -- the picture is taken from what the user sees
    if not s then begin() end
    if rect and underKeyboard(rect) then rect, s.simple = nil, true end -- the outline moves instead
    if s.view then
        launcher("dragShape", rect and DragShape.message("grab", rect, {}) or "none;;")
    else
        local bb = Dev().screen.bb
        local c = rect and not s.eink and DragShape.clip(rect, bb:getWidth(), bb:getHeight())
        if c and c.w == rect.w and c.h == rect.h then -- only a window that is wholly on the screen has a whole picture
            picture_kept = buffer(picture_kept, c.w, c.h, bb)
            picture_kept:blitFrom(bb, 0, 0, c.x, c.y, c.w, c.h)
            s.picture = picture_kept
        end
        showLayer()
    end
end

--- Where the shape belongs now. Cheap: drawing happens once for all touches that are waiting.
function DragShape.to(rect, style)
    if not s then DragShape.grab() end
    DragShape.stats.touches = DragShape.stats.touches + 1
    if rect and s.simple and style == "window" then style = "outline" end
    local r = rect and { x = floor(rect.x), y = floor(rect.y), w = floor(rect.w), h = floor(rect.h) }
    if r and s.eink then
        local g = DragShape.EINK_GRID
        r.x, r.y = floor(r.x / g + 0.5) * g, floor(r.y / g + 0.5) * g
    end
    local w = s.want
    if r and w and w.x == r.x and w.y == r.y and w.w == r.w and w.h == r.h and s.style == style
        and s.drawn == #s.points then return end
    if r and w and not s.eink and s.style ~= "bar" and style ~= "bar"
        and (style == "place" or s.style == "place") then leap(w, s.style, r, style) end
    s.want, s.style = r, style
    plan()
end

--- True once the shape shows the window's picture, so the window itself can be left out of the repaint.
function DragShape.ready()
    if not s or s.eink or s.simple or not s.shown then return false end
    if s.view then
        if not s.has_picture then s.has_picture = launcher("dragReady") == "1" end
        return s.has_picture
    end
    return s.picture ~= nil
end

--- The drag is over: shape and trail go, together with the repaint of what the drag changed.
function DragShape.finish()
    if not s then return end
    local was = s
    UI():unschedule(frame)
    overNative(nil)
    if was.view then
        s = nil
        -- after the repaint, so that the window is there before its picture goes
        UI():tickAfterNext(function() if not s then launcher("dragShape", "end;;") end end)
        return
    end
    if was.scene and was.shown then copyBack(Dev().screen.bb, was.shown) end
    s = nil
    if was.layer then
        local stack = UI()._window_stack
        for i = #stack, 1, -1 do if stack[i].widget == layer then table.remove(stack, i) end end
        UI()._dirty[layer] = nil
    end
    local t = was.touched and DragShape.clip(was.touched, Dev().screen:getWidth(), Dev().screen:getHeight())
    if t then UI():setDirty("all", was.eink and "flashui" or "ui", require("ui/geometry"):new(t)) end
end

---------------------------------------------------------------- touches

-- Android says for each touch what made it. `android.lib` is asked for every event anyway.
local is_pen
local function listenForPen()
    local D = Dev()
    if is_pen ~= nil or not D:isAndroid() then return end
    is_pen = false
    local ok, android = pcall(require, "android")
    if not ok then return end
    local lib = android.lib
    android.lib = setmetatable({
        AMotionEvent_getAction = function(event)
            is_pen = lib.AMotionEvent_getToolType(event, 0) == 2 -- AMOTION_EVENT_TOOL_TYPE_STYLUS
            return lib.AMotionEvent_getAction(event)
        end,
    }, { __index = lib })
end

local pen -- the touch that may leave a trail: { start, on }

local wants -- see trailWhere

--- For an area that is drawn on (thumb input): fn(x, y) says whether a touch that starts there leaves a trail, also a
-- finger's and also without S Pen mode. nil ends it.
function DragShape.trailWhere(fn) wants = fn end

--- The touch that is down now leaves no trail from here on (the thumb area became a pointing stick).
function DragShape.dropTrail()
    if not pen then return end
    local was_on = pen.on
    pen = { off = true }
    if was_on and s and not s.want then DragShape.finish() end
end

local function trail(detector, tevs)
    local t = tevs[1]
    if pen and pen.off then
        if not t or t.id == -1 then pen = nil end
        return
    end
    local asked = pen and pen.asked or not pen and wants and t and t.x and t.y and wants(t.x, t.y)
    if not (asked or DragShape.penMode()) then pen = nil return end
    listenForPen()
    if not t or #tevs > 1 or t.id == -1 then
        local was_on = pen and pen.on
        pen = nil
        -- a drag of a window ends by itself
        if was_on and s and not s.want then s.ended = true UI():nextTick(function() if s and not s.want then DragShape.finish() end end) end
        return
    end
    if not (t.x and t.y) or is_pen == false and not asked then return end
    local pos = require("ui/geometry"):new{ x = t.x, y = t.y, w = 0, h = 0 }
    if Dev().screen:getTouchRotation() ~= 0 then pos = detector:adjustGesCoordinate({ ges = "pan", pos = pos }).pos end
    if not pen then pen = { asked = asked, start = pos, points = { { pos.x, pos.y } } } return end
    if not pen.on then
        pen.points[#pen.points + 1] = { pos.x, pos.y }
        if math.abs(pos.x - pen.start.x) + math.abs(pos.y - pen.start.y) < px(8) then return end
        pen.on = true
        if s and s.ended then -- the next stroke comes before the last one was cleared: no line between them
            local view = s.view
            DragShape.finish()
            if view then launcher("dragShape", "end;;") end
        end
        if not s then begin() showLayer() end
        for _, p in ipairs(pen.points) do s.points[#s.points + 1] = p end
    elseif s then
        if #s.points < DragShape.MAX_POINTS then s.points[#s.points + 1] = { pos.x, pos.y } end
    else -- the window drag it belonged to is over, the pen is not
        pen = nil
        return
    end
    plan()
end

--- Looks at the touches before the gestures are made of them. Once.
function DragShape.install()
    local input = Dev().input
    local detector = input and input.gesture_detector
    if not detector or detector._kos_drag then return end
    detector._kos_drag = true
    local usual = detector.PAN_THRESHOLD
    local feedEvent = detector.feedEvent
    detector.feedEvent = function(self, tevs)
        local ok, err = pcall(function()
            -- A finger on something that can be dragged needs no more than Android's own 8 dp to start; elsewhere a
            -- short slip must stay a tap.
            local t = tevs[1]
            if s and t and t.id ~= -1 and t.x and t.y and Dev().screen:getTouchRotation() == 0 then follow(t.x, t.y) end
            if t and t.id ~= -1 and t.x and t.y and #tevs == 1 and not self:getContact(t.slot) then
                local grip = Dev().screen:getTouchRotation() == 0
                    and require("apps/kos/windows").isGrip(t.x, t.y)
                self.PAN_THRESHOLD = grip and min(usual, Dev().screen:scaleByDPI(8)) or usual
            end
            trail(self, tevs)
        end)
        if not ok then require("logger").warn("DragShape:", err) end
        return feedEvent(self, tevs)
    end
end

return DragShape
