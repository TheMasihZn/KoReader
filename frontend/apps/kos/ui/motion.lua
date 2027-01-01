-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
How things move in UniOS, for every window, menu, dialog and button at once (functions/motionRules.function):

    1 pulse      what was just set glows once                       Motion.pulse(rect | function)
    2 expand     a window grows out of the thing that was touched   by itself, for whatever UIManager shows and closes
    3 crossfade  one icon turns into another through a blur         Motion.swap(rect), before the icon changes
    4 rubber     past the end a list gives way and comes back       Motion.rubber(x, d), Motion.nudge(rect, dx, dy)
    5 reveal     it grows as a rounded mask over the finished picture
    6 focus      what asks for an answer darkens the rest           widget.stage_focus = true (or a function)

Every movement is a written formula of the time that passed, smooth in place and speed. A late frame is left out, never
made up for. The windows themselves are painted once, before the first frame: moving is copying pixels. A touch ends a
movement at once, and work that is waiting starts after it, so nothing ever stands still half open. Nothing moves on
e-ink, nor without the setting kos_motion = true: masih (2026-12-30) wants the fire at the start to be the only
animation, so everything else changes at once. No movement is longer than Motion.LONGEST.

    Motion.open(rect | function)  the next repaint shows something new there (a window inside the Workspace)
    Motion.shut(rect)             the next repaint takes away what is there now
    Motion.settle(rect, dx, dy)   a list let go past its end; Motion.atEnd(list, rect, way) for lists that go round
    Motion.from(rect)             the thing that was touched, when it is known better than the finger's place
A widget with `no_motion = true` just appears. UIManager:forceRePaint() never animates: slow work follows it.
]]

local floor, max, min, exp, sin, cos, pi = math.floor, math.max, math.min, math.exp, math.sin, math.cos, math.pi

local Motion = {
    LONGEST = 0.26,   -- seconds
    SPEED = 34,       -- 1 / seconds: of the spring that opens and closes
    NUDGE_SPEED = 24,
    PULSE = 0.36, SWAP = 0.18,
    SMALLEST = 0.6,   -- the first size of what opens, of its real one
    DIM = 0.32,       -- how dark the rest gets behind a question
    stats = { frames = 0, worst = 0, runs = 0 },
}

---------------------------------------------------------------- the formulas (pure)

--- From 0 to 1: a critically damped spring let go at rest. Starts and ends without speed.
function Motion.ease(t, w)
    if t <= 0 then return 0 end
    local a = (w or Motion.SPEED) * t
    return 1 - (1 + a) * exp(-a)
end

--- The same spring after a push: from 0 out to 1 (at t = 1 / w) and back to 0.
function Motion.push(t, w)
    if t <= 0 then return 0 end
    local a = (w or Motion.NUDGE_SPEED) * t
    return a * exp(1 - a)
end

--- 0, up to 1 and back to 0 in T seconds, flat at both ends.
function Motion.bump(t, T)
    if t <= 0 or t >= T then return 0 end
    return sin(pi * t / T) ^ 2
end

--- From 0 to 1 in T seconds, flat at both ends.
function Motion.cross(t, T)
    if t <= 0 then return 0 elseif t >= T then return 1 end
    return (1 - cos(pi * t / T)) / 2
end

--- How far something follows a finger that is `x` past the end; it never goes further than `d`.
function Motion.rubber(x, d)
    if d <= 0 then return 0 end
    local a = math.abs(x)
    local y = d * (1 - 1 / (a * 0.55 / d + 1))
    return x < 0 and -y or y
end

--- `v` as it is inside lo … hi, and on a rubber band outside of it.
function Motion.stretch(v, lo, hi, d)
    if v < lo then return lo + Motion.rubber(v - lo, d) end
    if v > hi then return hi + Motion.rubber(v - hi, d) end
    return v
end

--- The rectangle between a (p = 0) and b (p = 1).
function Motion.between(a, b, p)
    local r = {}
    for _, k in ipairs{ "x", "y", "w", "h" } do r[k] = a[k] + (b[k] - a[k]) * p end
    return r
end

--- The first size of what opens, as a part of its real one; a and b: how wide and how high the touched thing is beside it.
function Motion.size(a, b) return max(Motion.SMALLEST, min(1, max(a, b))) end

--- Where something of the size of `to` begins when it comes out of `from`: in the same shape, so that nothing in it is cut
-- or stretched, and not smaller than 0.6 of itself, so that it can be read from the first picture on. Its middle is the
-- middle of `from`, as far as it then fits into w × h.
function Motion.start(from, to, w, h)
    local s = Motion.size(from.w / to.w, from.h / to.h)
    local r = { w = to.w * s, h = to.h * s }
    r.x = max(0, min(w - r.w, from.x + from.w / 2 - r.w / 2))
    r.y = max(0, min(h - r.h, from.y + from.h / 2 - r.h / 2))
    return r
end

--- How far a rounded corner of radius r cuts into row i (0 = the outermost row).
function Motion.inset(r, i)
    if i >= r then return 0 end
    local y = r - i - 0.5
    return r - math.sqrt(max(0, r * r - y * y))
end

--- Blurs w × h pixels of 4 bytes, from → to, by a box that reaches `reach` pixels (also part of one) to each side.
function Motion.blur(from, to, w, h, reach, between)
    local n = floor(reach)
    local f = reach - n
    local size = 2 * n + 1 + 2 * f
    local function pass(src, dst, count, length, step, line)
        for l = 0, count - 1 do
            local base = l * line
            for c = 0, 3 do
                local o = base + c
                local last = o + (length - 1) * step
                local sum = 0
                for k = -n, n do sum = sum + src[o + max(0, min(length - 1, k)) * step] end
                for i = 0, length - 1 do
                    local a, b = o + (i - n - 1) * step, o + (i + n + 1) * step
                    if a < o then a = o end
                    if b > last then b = last end
                    dst[o + i * step] = floor((sum + f * (src[a] + src[b])) / size + 0.5)
                    local out = o + (i - n) * step
                    sum = sum + src[b] - src[out < o and o or out]
                end
            end
        end
    end
    pass(from, between, h, w, 4, w * 4)
    pass(between, to, w, h, w * 4, 4)
end

---------------------------------------------------------------- what the module works on

local function UI() return require("ui/uimanager") end
local function Dev() return require("device") end
local function now() local time = require("ui/time") return time.to_s(time.now()) end
local function dp(n) return require("apps/kos/winstyle").dp(n) end

function Motion.enabled()
    if Motion.off then return false end
    if not (G_reader_settings and G_reader_settings:isTrue("kos_motion")) then return false end
    return not Dev():hasEinkScreen()
end

local function whole(r)
    local x, y = floor(r.x + 0.5), floor(r.y + 0.5)
    return { x = x, y = y, w = floor(r.x + r.w + 0.5) - x, h = floor(r.y + r.h + 0.5) - y }
end

local function clip(r, w, h)
    if not r or not r.x then return end
    r = whole(r)
    local x, y = max(0, r.x), max(0, r.y)
    local c = { x = x, y = y, w = min(w, r.x + r.w) - x, h = min(h, r.y + r.h) - y }
    return c.w > 0 and c.h > 0 and c or nil
end

local function union(a, b)
    if not a then return b end
    if not b then return a end
    local x, y = min(a.x, b.x), min(a.y, b.y)
    return { x = x, y = y, w = max(a.x + a.w, b.x + b.w) - x, h = max(a.y + a.h, b.y + b.h) - y }
end

-- A buffer like the screen's, kept for the next time while the size stays.
local kept = {}
local function buffer(name, w, h, like)
    local BB = require("ffi/blitbuffer")
    local b = kept[name]
    if b and (b:getWidth() ~= w or b:getHeight() ~= h or b:getType() ~= like:getType()) then b:free() b = nil end
    b = b or BB.new(w, h, like:getType())
    b:setInverse(like:getInverse()) -- night mode: copying must not turn the colours round
    kept[name] = b
    return b
end

local function copyScreen(name, bb)
    local w, h = bb:getWidth(), bb:getHeight()
    local b = buffer(name, w, h, bb)
    b:blitFrom(bb, 0, 0, 0, 0, w, h)
    return b
end

local function blit(bb, src, r, a)
    if r.w <= 0 or r.h <= 0 then return end
    if a and a < 1 then bb:addblitFrom(src, r.x, r.y, r.x, r.y, r.w, r.h, a)
    else bb:blitFrom(src, r.x, r.y, r.x, r.y, r.w, r.h) end
end

--- Calls fn(x, y, w, h) for the pieces of a rectangle with round corners.
local function rounded(r, radius, fn)
    radius = floor(min(radius, r.w / 2, r.h / 2))
    for i = 0, radius - 1 do
        local cut = floor(Motion.inset(radius, i) + 0.5)
        fn(r.x + cut, r.y + i, r.w - 2 * cut, 1)
        fn(r.x + cut, r.y + r.h - 1 - i, r.w - 2 * cut, 1)
    end
    fn(r.x, r.y + radius, r.w, r.h - 2 * radius)
end

--- Calls fn for the four pieces of a w × h screen around rectangle d.
local function around(d, w, h, fn)
    fn{ x = 0, y = 0, w = w, h = d.y }
    fn{ x = 0, y = d.y + d.h, w = w, h = h - d.y - d.h }
    fn{ x = 0, y = d.y, w = d.x, h = d.h }
    fn{ x = d.x + d.w, y = d.y, w = w - d.x - d.w, h = d.h }
end

local function refresh(r)
    local Screen = Dev().screen
    r = clip(r, Screen:getWidth(), Screen:getHeight())
    if r then Screen:refreshFast(r.x, r.y, r.w, r.h) end
end

--- Where two pictures of the screen differ, or nil.
function Motion.changed(a, b)
    local ffi = require("ffi")
    local w, h = a:getWidth(), a:getHeight()
    local bytes = ({ [require("ffi/blitbuffer").TYPE_BBRGB32] = 4 })[a:getType()]
    if not bytes or a.stride ~= b.stride then return { x = 0, y = 0, w = w, h = h } end
    local pa, pb = ffi.cast("const uint8_t *", a.data), ffi.cast("const uint8_t *", b.data)
    local stride = tonumber(a.stride)
    local function same(y)
        local qa, qb = ffi.cast("const uint32_t *", pa + y * stride), ffi.cast("const uint32_t *", pb + y * stride)
        for x = 0, w - 1 do if qa[x] ~= qb[x] then return false end end
        return true
    end
    local top, bottom = 0, h - 1
    while top < h and same(top) do top = top + 1 end
    if top == h then return nil end
    while same(bottom) do bottom = bottom - 1 end
    local left, right = w, -1
    for y = top, bottom do
        local qa, qb = ffi.cast("const uint32_t *", pa + y * stride), ffi.cast("const uint32_t *", pb + y * stride)
        for x = 0, left - 1 do if qa[x] ~= qb[x] then left = x break end end
        for x = w - 1, right + 1, -1 do if qa[x] ~= qb[x] then right = x break end end
    end
    return { x = left, y = top, w = right - left + 1, h = bottom - top + 1 }
end

---------------------------------------------------------------- the thing that was touched

local touched -- { x, y, w, h, at }

--- The thing that was touched: what opens now grows out of it.
function Motion.from(rect)
    if rect and rect.w and rect.w > 0 and rect.x then
        touched = { x = rect.x, y = rect.y, w = rect.w, h = rect.h, at = now() }
    end
end

-- A touch: a finger's breadth around it, until something smaller says that it is meant (GestureRange).
local function finger(pos)
    local half = dp(24)
    touched = { x = pos.x - half, y = pos.y - half, w = 2 * half, h = 2 * half, at = now(), rough = true }
end

--- GestureRange calls this for whatever takes a tap: the smallest of them is what the finger meant.
function Motion.hit(range, ges)
    if not (touched and ges and (ges.ges == "tap" or ges.ges == "hold")) then return end
    if not (range and range.w and range.w > 0 and range.h > 0) then return end
    local Screen = Dev().screen
    if range.w * range.h > Screen:getWidth() * Screen:getHeight() / 4 then return end
    if touched.rough or range.w * range.h < touched.w * touched.h then
        Motion.from(range)
        if ges.ges == "tap" then Motion.press(range) end
    end
end

local function origin()
    if touched and now() - touched.at < 1.2 then return touched end
end

--- The thing that was touched a moment ago, as a new Geom, or nil.
function Motion.touched()
    local r = origin()
    return r and require("ui/geometry"):new{ x = floor(r.x), y = floor(r.y), w = floor(r.w), h = floor(r.h) }
end

---------------------------------------------------------------- movements

local effects = {}  -- running: { rect =, draw = function(bb, t) → true while it goes on, finish = function(bb), start = }
local waiting = {}  -- asked for, starting with the next repaint
local pulses = {}
local next_at = 0
local installed

local function screen() return Dev().screen end

--- Is anything moving?
function Motion.running() return effects[1] ~= nil end

--- Ends every movement: the screen shows what it was moving to.
function Motion.finish(quiet)
    if not effects[1] then return end
    local bb, all = screen().bb, nil
    for _, e in ipairs(effects) do
        e.finish(bb)
        all = union(all, e.rect)
    end
    effects = {}
    if not quiet and all then refresh(all) end
    return all
end

local function add(e)
    e.start = now()
    effects[#effects + 1] = e
    Motion.stats.runs = Motion.stats.runs + 1
    next_at = 0
end

local function frame()
    local bb, t, all = screen().bb, now(), nil
    local began = t
    for i = #effects, 1, -1 do
        local e = effects[i]
        local going, part = false, nil
        if t - e.start < Motion.LONGEST * 2 then going, part = e.draw(bb, t - e.start) end
        if not going then
            e.finish(bb)
            table.remove(effects, i)
        end
        -- part: all that this frame changed; false when it is the same as the one before
        if not going or part ~= false then all = union(all, going and part or e.rect) end
    end
    if all then refresh(all) end
    local took = now() - began
    local s = Motion.stats
    s.frames, s.worst = s.frames + 1, max(s.worst, took)
    -- a slow machine sees fewer frames; one that is far too slow sees the end at once
    if took > 0.09 then Motion.finish() end
    next_at = now() + max(0.004, took * 0.25)
end

local grow -- the kernel's (kernel/qcore/src/grow.rs), false when this APK's kernel is older
local function grown(bb, picture, d, r, radius, seen)
    if grow == nil then grow = require("apps/kos/qcore").grow() or false end
    if not grow or bb:getType() ~= require("ffi/blitbuffer").TYPE_BBRGB32 then return blit(bb, picture, d, seen) end
    local function inMemory(q)
        local x, y, w, h = bb:getPhysicalRect(q.x, q.y, q.w, q.h)
        return { x = x, y = y, w = w, h = h }
    end
    grow(bb, picture, inMemory(d), inMemory(r), radius, seen)
end

--- `picture` holds the thing that opens or closes, `ground` what is there without it. p: how open it is.
local function reveal(o)
    local w, h = o.picture:getWidth(), o.picture:getHeight()
    local d, full = o.rect, { x = 0, y = 0, w = w, h = h }
    local from = o.mask and o.from or Motion.start(o.from, d, w, h)
    local radius = require("apps/kos/winstyle").size(8)
    local dims = o.dim and full
    local before, last
    local longest = max(d.w - from.w, d.h - from.h, math.abs(d.x - from.x), math.abs(d.y - from.y), 1)
    local function paint(bb, p)
        local r = whole(Motion.between(from, d, p))
        -- the finished picture, whole at any size; at the start the old thing shines through
        local seen, old = min(1, 0.25 + p * 3), before
        -- in whole pixels the end of the movement stands still for some frames: nothing to do again
        if last and not dims and seen == last.seen and r.x == last.x and r.y == last.y and r.w == last.w and r.h == last.h then return false end
        last = { x = r.x, y = r.y, w = r.w, h = r.h, seen = seen }
        if dims then
            blit(bb, o.ground, full)
            require("apps/kos/ui/sky").shade(bb, 0, 0, w, h, Motion.DIM * p)
        elseif before then
            blit(bb, o.ground, before)
        end
        if o.mask then -- the same thing with more in it unrolls from its upper left corner; its words keep their size
            local dx, dy = d.x - r.x, d.y - r.y
            rounded(r, radius, function(x, y, pw, ph)
                local left, top = max(0, -x, -x - dx), max(0, -y, -y - dy)
                x, y = x + left, y + top
                pw = min(pw - left, w - x, d.x + d.w - x - dx)
                ph = min(ph - top, h - y, d.y + d.h - y - dy)
                if pw <= 0 or ph <= 0 then return end
                if seen < 1 then bb:addblitFrom(o.picture, x, y, x + dx, y + dy, pw, ph, seen)
                else bb:blitFrom(o.picture, x, y, x + dx, y + dy, pw, ph) end
            end)
        else
            grown(bb, o.picture, d, r, radius, seen)
        end
        before = clip(r, w, h)
        return not dims and union(old, before) or nil
    end
    return {
        rect = dims or clip(union(d, from), w, h),
        draw = function(bb, t)
            local p = Motion.ease(t)
            if t > 0 and ((1 - p) * longest < 0.7 or t >= Motion.LONGEST) then return false end
            return true, paint(bb, o.closing and 1 - p or p)
        end,
        finish = function(bb) blit(bb, o.closing and o.ground or o.picture, dims or clip(union(d, from), w, h)) end,
    }
end

-- A small piece of the screen as plain pixels.
local function patch(bb, r)
    local BB = require("ffi/blitbuffer")
    local p = BB.new(r.w, r.h, bb:getType())
    p:setInverse(bb:getInverse())
    p:blitFrom(bb, 0, 0, r.x, r.y, r.w, r.h)
    return p
end

local function crossfade(r, old, new)
    local BB, ffi = require("ffi/blitbuffer"), require("ffi")
    local mixed, between, out = patch(new, { x = 0, y = 0, w = r.w, h = r.h }), nil, nil
    local soft = G_reader_settings:nilOrTrue("kos_blur") and new:getType() == BB.TYPE_BBRGB32 and tonumber(mixed.stride) == r.w * 4
    if soft then
        between = ffi.new("uint8_t[?]", r.w * r.h * 4)
        out = patch(new, { x = 0, y = 0, w = r.w, h = r.h })
    end
    local reach = max(1, min(r.w, r.h) / 10)
    return {
        small = true, rect = r,
        draw = function(bb, t)
            if t >= Motion.SWAP then return false end
            mixed:blitFrom(old, 0, 0, 0, 0, r.w, r.h)
            mixed:addblitFrom(new, 0, 0, 0, 0, r.w, r.h, Motion.cross(t, Motion.SWAP))
            local shown = mixed
            if soft then
                Motion.blur(ffi.cast("uint8_t *", mixed.data), ffi.cast("uint8_t *", out.data), r.w, r.h,
                    reach * Motion.bump(t, Motion.SWAP), between)
                shown = out
            end
            bb:blitFrom(shown, r.x, r.y, 0, 0, r.w, r.h)
            return true
        end,
        finish = function(bb)
            bb:blitFrom(new, r.x, r.y, 0, 0, r.w, r.h)
            for _, b in ipairs{ old, new, mixed, out or mixed } do b:free() end
        end,
    }
end

local function glow(r, base)
    local Style = require("apps/kos/winstyle")
    local c = Style.color(Style.palette(Style.dark()).accent)
    local red, green, blue = c:getR(), c:getG(), c:getB()
    return {
        small = true, rect = r,
        draw = function(bb, t)
            if t >= Motion.PULSE then return false end
            bb:blitFrom(base, r.x, r.y, 0, 0, r.w, r.h)
            local a = floor(110 * Motion.bump(t, Motion.PULSE) + 0.5)
            if a > 0 then
                local colour = require("ffi/blitbuffer").ColorRGB32(red, green, blue, a)
                rounded(r, dp(8), function(x, y, w, h)
                    if w <= 0 or h <= 0 then return end
                    if bb.blendRectRGB32 then return bb:blendRectRGB32(x, y, w, h, colour) end
                    for py = y, y + h - 1 do for px = x, x + w - 1 do bb:setPixelBlend(px, py, colour) end end
                end)
            end
            return true
        end,
        finish = function(bb) bb:blitFrom(base, r.x, r.y, 0, 0, r.w, r.h) base:free() end,
    }
end

-- What is in r moves by dx, dy times way(t) and ends in its place.
local function shift(r, base, dx, dy, way)
    local far = max(math.abs(dx), math.abs(dy))
    return {
        small = true, rect = r,
        draw = function(bb, t)
            local p = way(t)
            if t > 1 / Motion.NUDGE_SPEED and p * far < 0.7 then return false end
            local x, y = floor(dx * p + 0.5), floor(dy * p + 0.5)
            -- the gap takes the outermost row or column of what moved away
            for i = 0, math.abs(y) - 1 do
                bb:blitFrom(base, r.x, y > 0 and r.y + i or r.y + r.h - 1 - i, 0, y > 0 and 0 or r.h - 1, r.w, 1)
            end
            for i = 0, math.abs(x) - 1 do
                bb:blitFrom(base, x > 0 and r.x + i or r.x + r.w - 1 - i, r.y, x > 0 and 0 or r.w - 1, 0, 1, r.h)
            end
            bb:blitFrom(base, r.x + max(0, x), r.y + max(0, y), max(0, -x), max(0, -y), r.w - math.abs(x), r.h - math.abs(y))
            return true
        end,
        finish = function(bb) bb:blitFrom(base, r.x, r.y, 0, 0, r.w, r.h) base:free() end,
    }
end

---------------------------------------------------------------- what others ask for

local function ready() return installed and Motion.enabled() end

--- from: what it grows out of, when that is not what was touched (a window that changes its size).
function Motion.open(rect, from) if ready() then waiting.open = { rect = rect, from = from and whole(from) } end end

--- to: where it goes, when it does not just vanish (a window that is minimized).
function Motion.shut(rect, to)
    if not ready() then return end
    rect = type(rect) == "function" and rect() or rect
    if rect then waiting.shut = { rect = whole(rect), from = to } end
end

--- Before an icon (or anything small) changes: old and new cross over in a blur.
function Motion.swap(rect)
    if not (ready() and rect and rect.w and rect.x) or effects[1] or waiting.open then return end
    local bb = screen().bb
    local r = clip(rect, bb:getWidth(), bb:getHeight())
    if not r or r.w * r.h > dp(120) ^ 2 or #waiting > 5 then return end
    for _, s in ipairs(waiting) do if s.r.x == r.x and s.r.y == r.y then return end end
    waiting[#waiting + 1] = { r = r, old = patch(bb, r), at = now() }
end

--- A button is pressed: if only its own face is another one afterwards (Play and Pause), the two cross over.
function Motion.press(rect)
    if not ready() or effects[1] then return end
    local bb, margin = screen().bb, 3
    local bw, bh = bb:getWidth(), bb:getHeight()
    local r = clip(rect, bw, bh)
    if not r or r.w * r.h > dp(120) ^ 2 then return end
    local wide = clip({ x = r.x - margin, y = r.y - margin, w = r.w + 2 * margin, h = r.h + 2 * margin }, bw, bh)
    for i = #waiting, 1, -1 do if waiting[i].press then table.remove(waiting, i).old:free() end end
    waiting[#waiting + 1] = { r = wide, old = patch(bb, wide), at = now(), press = true, margin = min(margin, r.x - wide.x, r.y - wide.y) }
end

--- What was just set answers with one glow. rect: a rectangle, or a function that gives it once everything is painted.
function Motion.pulse(rect)
    if ready() and #pulses < 3 then pulses[#pulses + 1] = { rect = rect, at = now() } end
end

--- A list that is at its end gives way in the direction of the finger and comes back.
function Motion.nudge(rect, dx, dy)
    if not (ready() and rect and rect.x) then return end
    waiting.nudge = { rect = rect, dx = dx or 0, dy = dy or 0, way = Motion.push }
    UI():setDirty(nil, "fast", require("ui/geometry"):new{ x = rect.x, y = rect.y, w = 1, h = 1 })
end

--- The finger let go of something that was drawn dx, dy past its end: it comes back from there.
function Motion.settle(rect, dx, dy)
    if not (ready() and rect and rect.x) then return end
    waiting.nudge = { rect = rect, dx = dx, dy = dy, way = function(t) return 1 - Motion.ease(t, Motion.NUDGE_SPEED) end }
end

--- For lists that go round: the first swipe past an end gives way (true: stay here), a second one goes on.
-- way: 1 = before the start, -1 = past the end; the list lies left to right, as its pages do.
function Motion.atEnd(list, rect, way)
    if not (ready() and rect and rect.x) then return false end
    local t = now()
    if list._motion_end == way and t - (list._motion_end_at or 0) < 1.5 then list._motion_end = nil return false end
    list._motion_end, list._motion_end_at = way, t
    Motion.nudge(rect, way * Motion.give(), 0)
    return true
end

--- How far a list gives way when a swipe or a key finds its end.
function Motion.give() return dp(26) end

---------------------------------------------------------------- the rest darkens behind a question

local clean -- the widget the darkness lies under, while Motion's buffer "clean" holds the screen without it

local function stages(widget)
    local s = widget.stage_focus
    if type(s) == "function" then s = s(widget) end
    return s and true or false
end

-- The topmost window that asks for an answer; toasts are above everything and stay as they are.
local function stage()
    local stack = UI()._window_stack
    for i = #stack, 1, -1 do
        if stages(stack[i].widget) then return stack[i].widget, i end
    end
end

local function dimming() return installed and not Dev():hasEinkScreen() and not (G_reader_settings and G_reader_settings:isFalse("kos_focus")) end

--- Does this window of UIManager lie in the darkness behind a question? Then how dark it is, else nil.
function Motion.darkness(w)
    if not clean then return end
    local stack = UI()._window_stack
    for i = #stack, 1, -1 do
        if stack[i].widget == w then return end
        if stack[i].widget == clean then return Motion.DIM end
    end
end

-- Before a repaint: is something below the darkness painted again? Then it all is, from the untouched picture.
local function prepareStage(um)
    local top, at = nil, nil
    if dimming() then top, at = stage() end
    if clean and clean ~= top then
        -- another question, or none any more: everything below is painted without the darkness
        local bb, b = screen().bb, kept.clean
        if b and b:getWidth() == bb:getWidth() and b:getHeight() == bb:getHeight() then blit(bb, b, { x = 0, y = 0, w = bb:getWidth(), h = bb:getHeight() }) end
        clean = nil
        local stack = um._window_stack
        local first = 1
        for i = #stack, 1, -1 do if stack[i].widget.covers_fullscreen then first = i break end end
        if stack[first] then um:setDirty(stack[first].widget, "ui", nil, nil, "uncovered") end -- only uncovered, its kept picture will do
    elseif clean and at then
        local stack = um._window_stack
        local first, below = 1, false
        for i = #stack, 1, -1 do if stack[i].widget.covers_fullscreen then first = i break end end
        local alone = next(um._dirty) and require("apps/kos/ui/own").before(um) or {} -- those become dark by themselves, the question stays as it is
        for i = first, at - 1 do below = below or um._dirty[stack[i].widget] and not alone[stack[i].widget] end
        if below then
            local bb = screen().bb
            if kept.clean:getWidth() == bb:getWidth() and kept.clean:getHeight() == bb:getHeight() then
                blit(bb, kept.clean, { x = 0, y = 0, w = bb:getWidth(), h = bb:getHeight() })
            end
            if first < at then um._dirty[stack[first].widget] = um._dirty[stack[first].widget] or "uncovered" end
        end
    end
    if top and not rawget(top, "_staged_paint") then
        local own, paint = rawget(top, "paintTo"), top.paintTo
        top._staged_paint = true
        top.paintTo = function(self, bb, x, y, dirty, below)
            if bb == screen().bb and stage() == self and (below or clean ~= self) then
                copyScreen("clean", bb)
                clean = self
                local Sky = require("apps/kos/ui/sky")
                Sky.shade(bb, 0, 0, bb:getWidth(), bb:getHeight(), Motion.DIM)
                -- the rows of the voice and back marks belong to the page too, unless they are a taskbar
                local Taskbar, full = package.loaded["apps/kos/wintaskbar"], screen().full_bb
                local marks = full and require("ui/dock").reserveRect()
                if marks and marks.h > 0 and not (Taskbar and Taskbar.hosted) then
                    Sky.shade(full, marks.x, marks.y, marks.w, marks.h, Motion.DIM)
                end
                um:setDirty(nil, "ui", nil, nil, true) -- darker, not changed
            end
            return paint(self, bb, x, y, dirty, below)
        end
        top._unstage = function() top.paintTo = own top._staged_paint = nil end
    end
end

---------------------------------------------------------------- one repaint

local METHODS = { "refreshFullImp", "refreshPartialImp", "refreshNoMergePartialImp", "refreshFlashPartialImp", "refreshUIImp",
    "refreshNoMergeUIImp", "refreshFlashUIImp", "refreshFastImp", "refreshA2Imp" }

-- Paints everything, but keeps it off the screen. Returns what the screen should have been told.
local function paintUnseen(repaint, um)
    local Screen, own, all = screen(), {}, nil
    for _, m in ipairs(METHODS) do
        own[m] = rawget(Screen, m) or false
        Screen[m] = function(_, x, y, w, h) all = union(all, { x = x, y = y, w = w, h = h }) end
    end
    local ok, err = pcall(repaint, um)
    for _, m in ipairs(METHODS) do Screen[m] = own[m] or nil end
    if not ok then error(err, 0) end
    return all
end

-- The place of a window that was just painted for the first time.
local function placeOf(widget, before, after)
    local w, h = after:getWidth(), after:getHeight()
    local d = widget and (widget.movable and widget.movable.dimen or widget.card)
    if d and d.w and d.w > 0 and d.x then return clip(d, w, h) end
    if widget and widget.covers_fullscreen then return { x = 0, y = 0, w = w, h = h } end
    return clip(Motion.changed(before, after), w, h)
end

local function repaintMoving(repaint, um)
    local bb = screen().bb
    local w, h = bb:getWidth(), bb:getHeight()
    local open, shut = waiting.open, waiting.shut
    waiting.open, waiting.shut = nil, nil
    local dark = clean ~= nil
    local before = copyScreen("before", bb)
    prepareStage(um)
    local seen = paintUnseen(repaint, um)
    if screen().bb ~= bb or bb:getWidth() ~= w then refresh{ x = 0, y = 0, w = w, h = h } return end -- turned meanwhile
    local after = copyScreen("after", bb)
    local dim = dark ~= (clean ~= nil)
    local o
    if open then
        local d
        if type(open.rect) == "function" then d = clip(open.rect(), w, h)
        elseif open.rect then d = clip(open.rect, w, h)
        else d = placeOf(open.widget, before, after) end
        if d then
            if open.widget then open.widget._motion_rect = d end
            local from = open.from or shut and shut.rect or origin()
            from = from and { x = from.x, y = from.y, w = from.w, h = from.h } or { x = d.x, y = d.y + d.h / 2, w = d.w, h = 1 }
            if open.widget then open.widget._motion_from = from end
            o = { picture = after, ground = before, rect = d, from = from, dim = dim, mask = open.from ~= nil }
            if not dim then around(d, w, h, function(r) blit(before, after, r) end) end
        end
    elseif shut then
        local d = clip(shut.rect, w, h)
        if d then
            local from = shut.from or { x = d.x + d.w * 0.1, y = d.y + d.h * 0.1, w = d.w * 0.8, h = d.h * 0.8 }
            o = { picture = before, ground = after, rect = d, from = from, dim = dim, closing = true }
        end
    end
    local all = seen
    if o then
        local e = reveal(o)
        add(e)
        -- outside of the movement everything is new already; inside of it is what was there
        if not o.closing then blit(bb, before, o.rect) end
        e.draw(bb, 0)
        all = union(seen, e.rect)
        next_at = now()
    end
    if all then refresh(all) end
end

local function startSmall()
    local bb = screen().bb
    local w, h = bb:getWidth(), bb:getHeight()
    local asked = {}
    for i = #waiting, 1, -1 do asked[i], waiting[i] = waiting[i], nil end
    for _, s in ipairs(asked) do
        local new = s.press and not effects[1] and now() - s.at < 0.5 and s.r.x + s.r.w <= w and s.r.y + s.r.h <= h and patch(bb, s.r)
        if new then
            local d = Motion.changed(s.old, new)
            if not d then -- not yet: a program may answer a moment later
                waiting[#waiting + 1] = s
            elseif d.x < s.margin or d.y < s.margin or d.x + d.w > s.r.w - s.margin or d.y + d.h > s.r.h - s.margin then
                s.old:free() -- more than the button is new: not one face for another
            else
                local e = crossfade(s.r, s.old, patch(bb, s.r))
                add(e)
                e.draw(bb, 0)
            end
            new:free()
        elseif effects[1] and not effects[1].small or now() - s.at > 0.5 or s.press then s.old:free()
        elseif s.r.x + s.r.w <= w and s.r.y + s.r.h <= h then
            local e = crossfade(s.r, s.old, patch(bb, s.r))
            add(e)
            e.draw(bb, 0)
        else s.old:free() end
    end
    local n = waiting.nudge
    waiting.nudge = nil
    if n and not effects[1] then
        local r = clip(type(n.rect) == "function" and n.rect() or n.rect, w, h)
        if r and (n.dx ~= 0 or n.dy ~= 0) then 
            local e = shift(r, patch(bb, r), n.dx, n.dy, n.way)
            add(e)
            e.draw(bb, 0)
        end
    end
    if pulses[1] and not effects[1] then
        local list = pulses
        pulses = {}
        for _, p in ipairs(list) do
            local ok, r = pcall(function() return type(p.rect) == "function" and p.rect() or p.rect end)
            r = ok and now() - p.at < 1 and clip(r, w, h)
            if r and type(r) == "table" then add(glow(r, patch(bb, r))) end
        end
    end
end

-- Is a window waiting to be painted? What a full-screen window covers stays marked for as long as it is covered.
local function dirty(um)
    local stack = um._window_stack
    for i = #stack, 1, -1 do
        if um._dirty[stack[i].widget] then return true end
        if stack[i].widget.covers_fullscreen then return false end
    end
    return false
end

--- Wraps UIManager once, after everything else that wraps its repaint.
function Motion.install()
    if installed then return end
    installed = true
    local um = UI()
    local logger = require("logger")
    local show, close, repaint, force, send, tasks = um.show, um.close, um._repaint, um.forceRePaint, um.sendEvent, um._checkTasks
    local forced = false

    um.show = function(self, widget, ...)
        local shown = show(self, widget, ...)
        if widget and ready() and not widget.toast and not widget.invisible and not widget.no_motion and #self._window_stack > 1
            and (not widget.covers_fullscreen or origin()) and not (waiting.open and waiting.open.widget == nil) then
            waiting.open = { widget = widget }
        end
        return shown
    end
    um.close = function(self, widget, ...)
        if widget and ready() then
            if waiting.open and waiting.open.widget == widget then waiting.open = nil end
            if widget._motion_rect and not widget.no_motion then
                for _, win in ipairs(self._window_stack) do
                    if win.widget == widget then
                        local d = widget.movable and widget.movable.dimen
                        waiting.shut = { rect = d and d.w > 0 and whole(d) or widget._motion_rect, from = widget._motion_from }
                    end
                end
                widget._motion_rect = nil
            end
        end
        local done = close(self, widget, ...)
        if widget and rawget(widget, "_unstage") then widget._unstage() end
        return done
    end
    local function painted(self, runs) -- a movement began: the main loop must not go to sleep first
        if effects[1] and Motion.stats.runs ~= runs then self._task_queue_dirty = true end
    end
    um._repaint = function(self, ...)
        local runs = Motion.stats.runs
        if effects[1] and (dirty(self) or self._refresh_stack[1] or self._refresh_func_stack[1]) then
            local all = Motion.finish(true)
            if all then self:setDirty(nil, "fast", require("ui/geometry"):new(clip(all, screen():getWidth(), screen():getHeight()))) end
        end
        if (waiting.open or waiting.shut) and dirty(self) and not forced and ready() then
            local ok, err = pcall(repaintMoving, repaint, self)
            if ok then return painted(self, runs) end
            logger.warn("Motion:", err)
            effects, waiting = {}, {}
            self:setDirty("all", "ui")
        elseif forced then
            waiting.open, waiting.shut = nil, nil
        end
        if dirty(self) then
            local ok, err = pcall(prepareStage, self)
            if not ok then logger.warn("Motion:", err) end
        end
        repaint(self, ...)
        if not forced and (waiting[1] or waiting.nudge or pulses[1]) and not effects[1] then
            local ok, err = pcall(startSmall)
            if not ok then logger.warn("Motion:", err) effects, waiting, pulses = {}, {}, {} end
        end
        painted(self, runs)
    end
    um.forceRePaint = function(self, ...)
        forced = true
        local ok, err = pcall(force, self, ...)
        forced = false
        if not ok then error(err, 0) end
    end
    -- while something moves, only the movement works; what is waiting comes right after it
    um._checkTasks = function(self)
        if not effects[1] then return tasks(self) end
        if now() >= next_at then
            local ok, err = pcall(frame)
            if not ok then logger.warn("Motion:", err) effects = {} self:setDirty("all", "ui") end
        end
        if not effects[1] then
            if pulses[1] and pcall(startSmall) and effects[1] then return self._checkTasks(self) end
            return tasks(self)
        end
        local time = require("ui/time")
        self._task_queue_dirty = false
        self._now = time.now()
        return time.s(next_at), self._now
    end
    um.sendEvent = function(self, event)
        local ges = event.handler == "onGesture" and event.args and event.args[1]
        if ges then
            if effects[1] then Motion.finish() end
            if ges.pos and (ges.ges == "touch" or ges.ges == "tap" or ges.ges == "hold") then finger(ges.pos) end
        end
        return send(self, event)
    end
end

return Motion
