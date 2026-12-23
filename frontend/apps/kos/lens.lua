--[[--
Lens: what a keyboard covers stays visible, bent into the space that is left.

masih 2026-12-23: the square that a keyboard covers is stretched and wrapped until it has the shape of
the space the keyboard wastes; a floating keyboard bends what is behind it around itself, like a
gravitational lens in front of a black hole. The program under it knows nothing of this: it goes on
drawing its full, unbent picture, and touches are mapped back into it.

Two mappings. Both are one-to-one and have an exact inverse. "Source" is the program's own, unbent
place; "screen" is where it is seen. Coordinates are continuous: pixel i covers [i, i+1).

1. Lens.gap: the covered band C (a rectangle, W x H) goes into a free space G of ANY shape inside it,
   given as the free pieces of each pixel row (rectangle, circle, two pieces beside each other...).
   L(y) = free length of the row at y, A(y) = free area above y, A = whole free area.

       screen -> source   v = A(y) / A          u = (free length left of x in this row) / L(y)
                          source = (C.x + u W,  C.y + v H)
       source -> screen   y: the row where A(y) = v A;   x: the place in it with u L(y) to its left

   This is the Knothe-Rosenblatt map. Its Jacobian is the constant A / (W H): every part of the
   covered picture gets the same share of the free area, so nothing is lost, whatever the shape.

2. Lens.hole: a rectangle K lies inside a wider rectangle O. The picture of the whole of O goes into
   the ring O minus K; at the edge of O nothing has moved, so it joins the rest without a seam.
   Pole c: the point that keeps its place when K is scaled up to O, on each axis
       c = K.lo + K.size * l / (l + r)      l, r = room between K and O on the two sides
   (a keyboard that touches the edge of the screen has its pole on that edge, and it still works).
   X, Y = distance from c as a share of the distance from c to O's edge on that side, both 0..1 in
   size. rho = max(|X|, |Y|) is 1 on the edge of O. On the ray through (X, Y) the edge of K is at
       a = rho / max(|X| / ax, |Y| / ay)    ax = K.w / O.w,  ay = K.h / O.h
   Along the ray, with k = a^2 / (1 - a)^2:
       screen -> source   s = rho - k (1 - rho)^2 / rho
       source -> screen   rho = 2k / (2k - s + sqrt(s^2 + 4k (1 - s)))
   Without the factor (1 - rho)^2 / (1 - a)^2 this is Einstein's equation of a point lens,
   s = rho - a^2 / rho, and a is its Einstein ring; the factor fades the lens out at the edge of O.
   s(a) = 0, s(1) = 1, s'(1) = 1 and s' >= 1 on the whole ring, so no two places ever share a picture.
   A keyboard as wide as O leaves no room beside it: then only the other axis is bent.

Everything in this file is pure (tools/corridor/lens_test.lua); apps/kos/lensview.lua puts it on the
screen. Saved as functions/keyboardLens.function: change both together.
]]

local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt

local Lens = {
    FULL = 0.995, -- a shape that fills this share of an axis leaves no room beside it
}

---------------------------------------------------------------- 1. any free space inside a band

local Gap = {}
Gap.__index = Gap

--- The free pieces of a band when `covered` (a list of rectangles) lies over it: one list of
-- {x0, x1} per pixel row, from left to right.
function Lens.freeRows(band, covered)
    local rows = {}
    for i = 0, band.h - 1 do
        local y = band.y + i
        local pieces = { { band.x, band.x + band.w } }
        for _, c in ipairs(covered) do
            if y >= c.y and y < c.y + c.h then
                local left = {}
                for _, p in ipairs(pieces) do
                    if c.x > p[1] then left[#left + 1] = { p[1], min(p[2], c.x) } end
                    if c.x + c.w < p[2] then left[#left + 1] = { max(p[1], c.x + c.w), p[2] } end
                end
                pieces = left
            end
        end
        rows[i + 1] = pieces
    end
    return rows
end

--- band {x, y, w, h}: what is covered, whole pixels. rows: band.h lists of {x0, x1}.
-- nil when there is no free space at all.
function Lens.gap(band, rows)
    local length, above, total = {}, { 0 }, 0
    local x0, x1, y0, y1
    for i = 1, band.h do
        local l = 0
        for _, p in ipairs(rows[i] or {}) do
            l = l + (p[2] - p[1])
            x0, x1 = min(x0 or p[1], p[1]), max(x1 or p[2], p[2])
        end
        if l > 0 then y0, y1 = y0 or i - 1, i end
        length[i] = l
        total = total + l
        above[i + 1] = total
    end
    if total <= 0 then return nil end
    return setmetatable({
        kind = "gap", band = band, rows = rows, length = length, above = above, total = total,
        -- where something is drawn, and where that comes from
        bounds = { x = x0, y = band.y + y0, w = x1 - x0, h = y1 - y0 },
        source = band,
    }, Gap)
end

function Gap:contains(x, y)
    local i = floor(y - self.band.y) + 1
    if i < 1 or i > self.band.h then return false end
    for _, p in ipairs(self.rows[i]) do
        if x >= p[1] and x < p[2] then return true end
    end
    return false
end

--- Screen to source; nil outside the free space.
function Gap:toSource(x, y)
    local b = self.band
    local i = floor(y - b.y) + 1
    if i < 1 or i > b.h then return nil end
    local before
    local acc = 0
    for _, p in ipairs(self.rows[i]) do
        if x >= p[1] and x < p[2] then before = acc + x - p[1] break end
        acc = acc + p[2] - p[1]
    end
    if not before then return nil end
    local t = y - b.y - (i - 1)
    return b.x + b.w * before / self.length[i],
           b.y + b.h * (self.above[i] + t * self.length[i]) / self.total
end

--- Source to screen; nil outside the covered band.
function Gap:toScreen(sx, sy)
    local b = self.band
    if sx < b.x or sx >= b.x + b.w or sy < b.y or sy >= b.y + b.h then return nil end
    local want = (sy - b.y) / b.h * self.total
    -- the last row that begins at or before `want`; rows without room are skipped by "last"
    local lo, hi = 1, b.h
    while lo < hi do
        local mid = floor((lo + hi + 1) / 2)
        if self.above[mid] <= want then lo = mid else hi = mid - 1 end
    end
    while self.length[lo] == 0 do lo = lo - 1 end -- only when rounding ran past the last row
    local len = self.length[lo]
    local t = min((want - self.above[lo]) / len, 1 - 1e-9)
    local left = (sx - b.x) / b.w * len
    local pieces = self.rows[lo]
    for i, p in ipairs(pieces) do
        local l = p[2] - p[1]
        if left < l or i == #pieces then
            return p[1] + min(left, l * (1 - 1e-12)), b.y + lo - 1 + t
        end
        left = left - l
    end
end

--- How much the picture shrinks at a source place: across, down (1 = not at all).
function Gap:scaleAt(sx, sy)
    local x, y = self:toScreen(sx, sy)
    if not x then return 1, 1 end
    local len = self.length[floor(y - self.band.y) + 1]
    return len / self.band.w, self.total / (self.band.h * len)
end

---------------------------------------------------------------- 2. around a floating shape

local Hole = {}
Hole.__index = Hole

--- The rectangle that takes part when a shape floats: `reach` times the shape's size on every side,
-- cut off at the screen. keep: rectangles that must not be bent (the dialog one types into); the side
-- where one lies ends there.
function Lens.reachRect(shape, screen, reach, keep)
    reach = reach or 0.6
    local dx, dy = floor(shape.w * reach), floor(shape.h * reach)
    local x0, y0 = max(screen.x, shape.x - dx), max(screen.y, shape.y - dy)
    local x1 = min(screen.x + screen.w, shape.x + shape.w + dx)
    local y1 = min(screen.y + screen.h, shape.y + shape.h + dy)
    for _, k in ipairs(keep or {}) do
        if k.x < x1 and k.x + k.w > x0 and k.y < y1 and k.y + k.h > y0 then
            -- cut on the side that costs least; a rectangle that the shape itself covers can't be kept
            local cuts = {}
            if k.y + k.h <= shape.y then cuts[#cuts + 1] = { k.y + k.h - y0, "top" } end
            if k.y >= shape.y + shape.h then cuts[#cuts + 1] = { y1 - k.y, "bottom" } end
            if k.x + k.w <= shape.x then cuts[#cuts + 1] = { k.x + k.w - x0, "left" } end
            if k.x >= shape.x + shape.w then cuts[#cuts + 1] = { x1 - k.x, "right" } end
            table.sort(cuts, function(a, b) return a[1] < b[1] end)
            local side = cuts[1] and cuts[1][2]
            if side == "top" then y0 = k.y + k.h elseif side == "bottom" then y1 = k.y
            elseif side == "left" then x0 = k.x + k.w elseif side == "right" then x1 = k.x end
        end
    end
    return { x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end

local function pole(k_lo, k_size, o_lo, o_size)
    local l, r = k_lo - o_lo, (o_lo + o_size) - (k_lo + k_size)
    if l + r <= 0 then return k_lo + k_size / 2 end
    return k_lo + k_size * l / (l + r)
end

--- shape: the rectangle that covers. outer: the rectangle around it that takes part (contains shape).
-- nil when the shape leaves no room on either axis.
function Lens.hole(shape, outer)
    local ax, ay = shape.w / outer.w, shape.h / outer.h
    local bend_x, bend_y = ax < Lens.FULL, ay < Lens.FULL
    if not (bend_x or bend_y) or shape.w <= 0 or shape.h <= 0 then return nil end
    return setmetatable({
        kind = "hole", shape = shape, bounds = outer, source = outer,
        ax = ax, ay = ay, bend_x = bend_x, bend_y = bend_y,
        cx = pole(shape.x, shape.w, outer.x, outer.w),
        cy = pole(shape.y, shape.h, outer.y, outer.h),
    }, Hole)
end

-- place -> X, Y and the lengths they are shares of. An axis that is not bent counts as 0.
function Hole:_shares(x, y)
    local o = self.bounds
    local dx, dy = x - self.cx, y - self.cy
    local ox = dx < 0 and self.cx - o.x or o.x + o.w - self.cx
    local oy = dy < 0 and self.cy - o.y or o.y + o.h - self.cy
    return (self.bend_x and ox > 0) and abs(dx) / ox or 0, (self.bend_y and oy > 0) and abs(dy) / oy or 0, dx, dy
end

-- distance from the pole (1 = edge of O) and k of the ray
function Hole:_ray(X, Y)
    local rho = max(X, Y)
    if rho == 0 then return 0, 0 end
    local a = rho / max(X / self.ax, Y / self.ay)
    return rho, a * a / ((1 - a) * (1 - a))
end

function Hole:_inside(x, y) -- inside O
    local o = self.bounds
    return x >= o.x and x < o.x + o.w and y >= o.y and y < o.y + o.h
end

function Hole:contains(x, y)
    if not self:_inside(x, y) then return false end
    local s = self.shape
    return not (x >= s.x and x < s.x + s.w and y >= s.y and y < s.y + s.h)
end

--- The factor by which the distance from the pole shrinks on the way to the source. Inside the shape
-- it goes on smoothly below 0 (lensview.lua interpolates across the edge).
function Hole:_factor(x, y)
    local X, Y, dx, dy = self:_shares(x, y)
    local rho, k = self:_ray(X, Y)
    if rho == 0 then return 0, dx, dy end
    return 1 - k * (1 - rho) * (1 - rho) / (rho * rho), dx, dy
end

--- Screen to source; nil outside O and on the shape itself.
function Hole:toSource(x, y)
    if not self:contains(x, y) then return nil end
    local f, dx, dy = self:_factor(x, y)
    f = max(0, f)
    return self.cx + (self.bend_x and dx * f or dx), self.cy + (self.bend_y and dy * f or dy)
end

--- Source to screen; nil outside O. The pole itself has no direction: it goes to the shape's nearest edge.
function Hole:toScreen(sx, sy)
    if not self:_inside(sx, sy) then return nil end
    local X, Y, dx, dy = self:_shares(sx, sy)
    if max(X, Y) < 1e-9 then return self:_nearestEdge(sx, sy) end
    local s, k = self:_ray(X, Y)
    local rho = 2 * k / (2 * k - s + sqrt(s * s + 4 * k * (1 - s)))
    local f = rho / s
    return self.cx + (self.bend_x and dx * f or dx), self.cy + (self.bend_y and dy * f or dy)
end

function Hole:_nearestEdge(sx, sy)
    local s, o = self.shape, self.bounds
    local best, bx, by = math.huge, sx, sy
    local function try(room, x, y)
        local d = abs(x - sx) + abs(y - sy)
        if room > 0 and d < best then best, bx, by = d, x, y end
    end
    if self.bend_y then
        try(s.y - o.y, sx, s.y - 1e-6)
        try(o.y + o.h - s.y - s.h, sx, s.y + s.h)
    end
    if self.bend_x then
        try(s.x - o.x, s.x - 1e-6, sy)
        try(o.x + o.w - s.x - s.w, s.x + s.w, sy)
    end
    return bx, by
end

--- How much the picture shrinks at a source place: across, down. Measured over one pixel.
function Hole:scaleAt(sx, sy)
    local x, y = self:toScreen(sx, sy)
    local x2 = self:toScreen(sx + 1, sy)
    local _, y3 = self:toScreen(sx, sy + 1)
    if not (x and x2 and y3) then return 1, 1 end
    return abs(x2 - x), abs(y3 - y)
end

---------------------------------------------------------------- for a keyboard

--- The mapping for a keyboard as apps/kos/kbdplace.lua describes it: { mode, rect, gap, visible }.
-- screen: {x, y, w, h}. covered: rectangles inside the gap that hold something else (a touchpad, keys).
-- keep: rectangles that stay as they are around a floating keyboard.
-- nil when nothing is to be bent: closed, docked with its own room, or no room left in the gap.
function Lens.forKeyboard(place, screen, covered, keep, reach)
    if not (place and place.visible and place.rect) then return nil end
    local r = place.rect
    r = { x = r.x, y = r.y, w = r.w, h = r.h }
    if place.mode == "split" and place.gap then
        local g = place.gap
        local taken = { { x = r.x, y = r.y, w = g.x - r.x, h = r.h }, { x = g.x + g.w, y = r.y, w = r.x + r.w - g.x - g.w, h = r.h },
            { x = g.x, y = r.y, w = g.w, h = g.y - r.y }, { x = g.x, y = g.y + g.h, w = g.w, h = r.y + r.h - g.y - g.h } }
        for _, c in ipairs(covered or {}) do taken[#taken + 1] = c end
        return Lens.gap(r, Lens.freeRows(r, taken))
    elseif place.mode == "floating" or place.mode == "reach" then
        return Lens.hole(r, Lens.reachRect(r, screen, reach, keep))
    end
    return nil
end

return Lens
