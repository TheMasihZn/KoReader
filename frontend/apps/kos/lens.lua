-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Lens: what a keyboard covers stays visible, bent into the space that is left.

masih 2026-12-23: the square that a keyboard covers is stretched and wrapped until it has the shape of
the space the keyboard wastes; a floating keyboard bends what is behind it around itself, like a
gravitational lens in front of a black hole. The program under it knows nothing of this: it goes on
drawing its full, unbent picture, and touches are mapped back into it.

Six mappings. All are one-to-one and have an exact inverse. "Source" is the program's own, unbent
place; "screen" is where it is seen. Coordinates are continuous: pixel i covers [i, i+1).

1. Lens.gap: the covered band C (a rectangle, W x H) goes into a free space G of ANY shape inside it,
   given as the free pieces of each pixel row (rectangle, circle, two pieces beside each other...).
   L(y) = free length of the row at y, A(y) = free area above y, A = whole free area.

       screen -> source   v = A(y) / A          u = (free length left of x in this row) / L(y)
                          source = (C.x + u W,  C.y + v H)
       source -> screen   y: the row where A(y) = v A;   x: the place in it with u L(y) to its left

   This is the Knothe-Rosenblatt map. Its Jacobian is the constant A / (W H): every part of the
   covered picture gets the same share of the free area, so nothing is lost, whatever the shape.

2. Lens.bridge: the same band, when the free space is open at the top (the gap of a split keyboard).
   masih 2026-12-23: a pointer that goes from the upper screen into the gap must keep its motion, like an
   object in an Einstein-Rosen bridge; everything must be differentiable. In Lens.gap the picture jumps
   at the edge of the band; here it narrows on the way, in a part of the screen above the keyboard.
   With B the top of the band, y0 < y1 < B < y2 (y2 = B + r, r a rounded corner), c(p) = (1 - cos pi p) / 2:

       t  = sy, or y0 + s / (1 + q s) with s = sy - y0 when something fills the end of the gap
       xi = c((t - y1) / (y2 - y1))                        0 above, 1 in the gap
       the free width: both sides move from the edge of the screen to the edge of the gap with xi; W / z wide
       v  = p / z + (1 - 1 / z) p (K - 1) / (K - p^2)      across: p, v = -1..1, share of the way from the
                                                           middle to the side, on the screen and in the source
       y  = t + e(x) c((t - y0) / (y1 - y0))               fills what the narrowing left free above the keys

   e(x) >= B - (the t where the side passes x), so nothing stays empty; equal to it but for its two ends,
   where it is rounded to stay differentiable. What that costs is a sliver behind the keyboard's corners.
   masih 2026-12-26: the halves shall compress what is behind them as a floating keyboard does, but all of it
   into the middle. v(p) is the lens equation of two equal masses, one behind each half, at sqrt(K) of the
   way: s = d + E^2 (1 / (b - d) - 1 / (b + d)), with E^2 such that the edge of the screen is seen at the edge
   of the keys. Space is open in the middle and dense beside the keys (K = 1.8: with a gap of 0.3 of the
   screen 0.5 and 0.1 of the size). A pointer slows down by the same share, because it keeps its speed in the source.
   Back: v(p) = v by Newton, t + e(x) c(...) = y is solved like Kepler's equation; both always rise.
   On the way in, the picture has to go sideways faster than down: Lens.pace holds the pointer back there.
   At y0 and everywhere inside, place and slope are continuous: a moving pointer never jumps or breaks its line.

3. Lens.hole: a rectangle K lies inside a wider rectangle O. What is behind K goes around it; at the rim
   nothing has moved, so it joins the rest without a seam.
   Pole c: the point that keeps its place when K is scaled up to O, on each axis
       c = K.lo + K.size * l / (l + r)      l, r = room between K and O on the two sides
   (a keyboard that touches the edge of the screen has its pole on that edge, and it still works).
   X, Y = distance from c as a share of the distance from c to O's edge on that side, both 0..1 in
   size. rho = |(X, Y)| in the norm (X^n + Y^n)^(1/n), n = 12: a rectangle with round corners, because the
   plain rectangle (n = infinity) has a crease along its diagonals. The rim is rho = 1; K's edge is at
       a = rho / |(X / ax, Y / ay)|         ax = K.w / O.w,  ay = K.h / O.h
   Along the ray, with k = a^2 / (1 - a)^2:
       screen -> source   s = rho - k (1 - rho)^2 / rho
       source -> screen   rho = 2k / (2k - s + sqrt(s^2 + 4k (1 - s)))
   Without the factor (1 - rho)^2 / (1 - a)^2 this is Einstein's equation of a point lens,
   s = rho - a^2 / rho, and a is its Einstein ring; the factor fades the lens out at the rim.
   s(a) = 0, s(1) = 1, s'(1) = 1 and s' >= 1 on the whole ring, so no two places ever share a picture.
   A keyboard as wide as O leaves no room beside it: then only the other axis is bent.
   The pole itself is seen all around K (the Einstein ring). A pointer that crosses it changes sides:
   Lens.glide carries it over there with its speed kept.

4. Lens.rows: two halves that were moved apart, or a floating keyboard (Lens.beside); what they cover stands beside them, each row in its own row.
6. Lens.strip: 1 to 1 as Lens.gap, joined to the page by a strip of n pixels (place.seam), and with what comes next.
5. Lens.pair: the same, bent as in 3 (place.smooth). Two halves that were moved apart, each with a lens as in 3 on its own side of the line half way.

Everything in this file is pure (tools/corridor/lens_test.lua); apps/kos/lensview.lua puts it on the
screen. Saved as functions/keyboardLens.function: change both together.
]]

local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt

local Lens = {
    FULL = 0.995, -- a shape that fills this share of an axis leaves no room beside it
    DENSITY = 1.8, -- K: how far behind the edge of the keys the two masses of a split keyboard stand
    NORM = 12,    -- how square the ring around a floating shape is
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
-- nil when there is no free space at all. even: every row stays in its row (Lens.rows).
function Lens.gap(band, rows, even)
    local length, weight, above, total = {}, {}, { 0 }, 0
    local x0, x1, y0, y1
    for i = 1, band.h do
        local l = 0
        for _, p in ipairs(rows[i] or {}) do
            l = l + (p[2] - p[1])
            x0, x1 = min(x0 or p[1], p[1]), max(x1 or p[2], p[2])
        end
        if l > 0 then y0, y1 = y0 or i - 1, i end
        length[i] = l
        weight[i] = even and 1 or l
        total = total + weight[i]
        above[i + 1] = total
    end
    if total <= 0 then return nil end
    return setmetatable({
        kind = "gap", band = band, rows = rows, length = length, weight = weight, above = above, total = total,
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
           b.y + b.h * (self.above[i] + t * self.weight[i]) / self.total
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
    local t = min((want - self.above[lo]) / self.weight[lo], 1 - 1e-9)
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
    local i = floor(y - self.band.y) + 1
    return self.length[i] / self.band.w, self.total / (self.band.h * self.weight[i])
end

--- Shapes anywhere on the screen, such as the halves of a keyboard that were moved apart: each row they cover is made
-- narrower and stands beside them, in the same row. Lines stay straight and every other row stays as it is.
-- nil when a row has less than a tenth of its width left.
function Lens.rows(shapes, screen)
    local x0, x1 = screen.x, screen.x + screen.w
    local top, bottom = math.huge, -math.huge
    for _, k in ipairs(shapes) do top, bottom = min(top, k.y), max(bottom, k.y + k.h) end
    top, bottom = max(screen.y, floor(top)), min(screen.y + screen.h, math.ceil(bottom))
    if bottom <= top then return nil end
    local band = { x = x0, y = top, w = x1 - x0, h = bottom - top }
    local rows = Lens.freeRows(band, shapes)
    for i = 1, band.h do
        local l = 0
        for _, p in ipairs(rows[i]) do l = l + p[2] - p[1] end
        if l < band.w / 10 then return nil end
    end
    return Lens.gap(band, rows, true)
end

--- One shape that floats, as Lens.rows. keep: rectangles that must stay as they are (the dialog one types into): the rows end
-- where one begins that stands beside the shape. shape is kept in the map.
function Lens.beside(shape, screen, keep)
    local x0, x1 = screen.x, screen.x + screen.w
    for _, k in ipairs(keep or {}) do
        if k.y < shape.y + shape.h and k.y + k.h > shape.y then
            if k.x + k.w <= shape.x then x0 = max(x0, math.ceil(k.x + k.w))
            elseif k.x >= shape.x + shape.w then x1 = min(x1, floor(k.x)) end
        end
    end
    local map = Lens.rows({ shape }, { x = x0, y = screen.y, w = x1 - x0, h = screen.h })
    if map then map.shape = shape end
    return map
end

---------------------------------------------------------------- 2. into a gap that is open at the top

local Bridge = {}
Bridge.__index = Bridge
local cos, acos, pi = math.cos, math.acos, math.pi

local function ramp(p) return p <= 0 and 0 or p >= 1 and 1 or (1 - cos(pi * p)) / 2 end

local MIN_ROOM = 24 -- pixels above the keyboard; with less the way in would be a jump again
local NEAR = 0.15   -- the share of a side, at the edge of the screen, where e(x) is rounded

--- band {x, y, w, h}: what is covered. mouth {x, y, w, h}: the free space, its top on the band's top.
-- room: how many pixels above the band may take part. shape(y): left, right edge of the free space in row
-- y, if it is not the whole mouth; never wider than the mouth. nil when there is too little room.
function Lens.bridge(band, mouth, room, shape)
    local l, r = mouth.x - band.x, band.x + band.w - mouth.x - mouth.w
    room = min(room, floor(0.7 * max(l, r)))
    if room < MIN_ROOM or mouth.w < 1 or mouth.h < 1 or max(l, r) < 1 then return nil end
    local B = band.y
    local y0, y1 = B - room, B - room / 2
    local round = min(0.06 * room, mouth.h / 4)
    local all, seen = band.y + band.h - y0, mouth.y + mouth.h - y0
    return setmetatable({
        kind = "bridge", band = band, mouth = mouth, shape = shape, l = l, r = r,
        m = l / (l + r), -- where the middle of the lens is, as a share of the width: nothing is squeezed more on one side
        B = B, y0 = y0, y1 = y1, y2 = B + round, hinge = round / 2,
        q = 1 / seen - 1 / all, -- 0 when the gap is as deep as the band
        bounds = { x = band.x, y = y0, w = band.w, h = seen },
        source = { x = band.x, y = y0, w = band.w, h = all },
    }, Bridge)
end

-- Both edges of the narrowing at height t.
function Bridge:_sides(t)
    local m, b = self.mouth, self.band
    local l, r = m.x, m.x + m.w
    if self.shape and t > self.B then l, r = self.shape(t) end
    local xi = ramp((t - self.y1) / (self.y2 - self.y1))
    return b.x + (l - b.x) * xi, b.x + b.w + (r - b.x - b.w) * xi
end

-- The lens across the free width l..r. p = -1..1 on the screen, v = -1..1 in the source, both from the middle.
local function across(p, z)
    local K = Lens.DENSITY
    local q = abs(p)
    local v
    if q <= 1 then v = q / z + (1 - 1 / z) * q * (K - 1) / (K - q * q)
    else v = 1 + (q - 1) * (1 / z + (1 - 1 / z) * (K + 1) / (K - 1)) end -- outside: straight on
    return p < 0 and -v or v
end

local function acrossBack(v, z)
    local K, want = Lens.DENSITY, min(1, abs(v))
    local lo, hi, p = 0, 1, want
    for _ = 1, 40 do
        local d = K - p * p
        local miss = p / z + (1 - 1 / z) * p * (K - 1) / d - want
        if miss > 0 then hi = p else lo = p end
        if abs(miss) < 1e-13 then break end
        p = p - miss / (1 / z + (1 - 1 / z) * (K - 1) * (K + p * p) / (d * d))
        if p <= lo or p >= hi then p = (lo + hi) / 2 end
    end
    return v < 0 and -p or p
end

--- e(x): how far column x is stretched down to the keyboard.
function Bridge:_stretch(x)
    local m, size, from = self.mouth, nil, nil
    if x < m.x then size, from = self.l, x - self.band.x
    elseif x > m.x + m.w then size, from = self.r, self.band.x + self.band.w - x
    else return 0 end
    local q = max(0, from / size)
    local D, E = self.y2 - self.y1, self.B - self.y1
    if q < NEAR then -- value, slope and curvature go on from NEAR; at the edge exactly E
        local w = NEAR * (1 - NEAR)
        local d0 = E - D * acos(1 - 2 * NEAR) / pi
        local d1 = -D / (pi * sqrt(w))
        local d2 = D * (1 - 2 * NEAR) / (2 * pi * w * sqrt(w))
        local z = NEAR - q
        local k = (E - d0 + d1 * NEAR - d2 / 2 * NEAR * NEAR) / (NEAR * NEAR * NEAR)
        return d0 - d1 * z + d2 / 2 * z * z + k * z * z * z
    end
    local d, h = E - D * acos(max(-1, 1 - 2 * q)) / pi, self.hinge
    if d >= h then return d elseif d <= -h then return 0 end
    return (d + h) * (d + h) / (4 * h)
end

--- Is (x, y) free? Above the band all is, below its top only the gap.
function Bridge:contains(x, y)
    local b = self.bounds
    if x < b.x or x >= b.x + b.w or y < b.y or y >= b.y + b.h then return false end
    if y < self.B then return true end
    local l, r = self.mouth.x, self.mouth.x + self.mouth.w
    if self.shape then l, r = self.shape(y) end
    return x >= l and x < r
end

-- The formula, also a little outside the free space (lenswarp.lua interpolates across its edges).
function Bridge:_back(x, y)
    local e, t = self:_stretch(x), y
    local y0, H = self.y0, self.y1 - self.y0
    if e > 0 and y > y0 then
        if y >= self.y1 + e then t = y - e else
            -- p + (e / H) c(p) = (y - y0) / H. Newton, kept between the last two sides of the answer.
            local g, want, lo, hi = e / H, (y - y0) / H, 0, 1
            local p = min(1, want / (1 + g))
            for _ = 1, 12 do
                local miss = p + g * (1 - cos(pi * p)) / 2 - want
                if miss > 0 then hi = p else lo = p end
                if abs(miss) < 1e-12 then break end
                p = p - miss / (1 + g * pi / 2 * math.sin(pi * p))
                if p <= lo or p >= hi then p = (lo + hi) / 2 end
            end
            t = y0 + p * H
        end
    end
    local l, r = self:_sides(t)
    local s, W, m = t - y0, self.band.w, self.m
    local d = (x - l) / (r - l) - m
    local side = d < 0 and m or 1 - m
    return self.band.x + W * (m + side * across(side > 0 and d / side or 0, W / (r - l))),
        y0 + (s > 0 and s / (1 - self.q * s) or s)
end

-- The free pieces of pixel row y, for lenswarp.lua.
function Bridge:_free(y)
    if y < self.B then return { { self.band.x, self.band.x + self.band.w } } end
    if self.shape then return { { self.shape(y + 0.5) } } end
    return { { self.mouth.x, self.mouth.x + self.mouth.w } }
end

--- Screen to source; nil on the keyboard and outside the part that takes part.
function Bridge:toSource(x, y)
    if not self:contains(x, y) then return nil end
    return self:_back(x, y)
end

--- Source to screen; nil outside. A few places lie behind the keyboard's corners: contains() is false there.
function Bridge:toScreen(sx, sy)
    local b = self.source
    if sx < b.x or sx >= b.x + b.w or sy < b.y or sy >= b.y + b.h then return nil end
    local s = sy - self.y0
    local t = self.y0 + s / (1 + self.q * s)
    local l, r = self:_sides(t)
    local d = (sx - b.x) / b.w - self.m
    local side = d < 0 and self.m or 1 - self.m
    local x = l + (r - l) * (self.m + side * acrossBack(side > 0 and d / side or 0, b.w / (r - l)))
    return x, t + self:_stretch(x) * ramp((t - self.y0) / (self.y1 - self.y0))
end

---------------------------------------------------------------- 3. around a floating shape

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

local function norm(X, Y) -- (X^n + Y^n)^(1/n), without tiny numbers
    local big = max(X, Y)
    if big == 0 then return 0 end
    return big * (1 + (min(X, Y) / big) ^ Lens.NORM) ^ (1 / Lens.NORM)
end

-- distance from the pole (1 = the rim) and k of the ray
function Hole:_ray(X, Y)
    local rho = norm(X, Y)
    if rho == 0 then return 0, 0 end
    local a = rho / norm(X / self.ax, Y / self.ay)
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
    if rho >= 1 then return 1, dx, dy end
    return 1 - k * (1 - rho) * (1 - rho) / (rho * rho), dx, dy
end

-- The free pieces of pixel row y, for lenswarp.lua.
function Hole:_free(y)
    local o, k = self.bounds, self.shape
    if y < k.y or y >= k.y + k.h then return { { o.x, o.x + o.w } } end
    return { { o.x, k.x }, { k.x + k.w, o.x + o.w } }
end

function Hole:_back(x, y)
    local f, dx, dy = self:_factor(x, y)
    return self.cx + (self.bend_x and dx * f or dx), self.cy + (self.bend_y and dy * f or dy)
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
    if s >= 1 then return sx, sy end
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
local function measured(self, sx, sy)
    local x, y = self:toScreen(sx, sy)
    local x2 = self:toScreen(sx + 1, sy)
    local _, y3 = self:toScreen(sx, sy + 1)
    if not (x and x2 and y3) then return 1, 1 end
    return abs(x2 - x), abs(y3 - y)
end
Hole.scaleAt, Bridge.scaleAt = measured, measured

---------------------------------------------------------------- 6. straight into the gap, joined by a strip of n pixels

-- masih, 2026-12-26: only the band is projected, nothing else bends; but the last row of the page and the first row of
-- the projection must connect. The keyboard gives up its uppermost n rows. In them, and only in them, the picture
-- narrows from the whole width to the gap's.
local Strip = {}
Strip.__index = Strip
local atan, tan, sqrt_ = math.atan, math.tan, math.sqrt

--- band: what the keyboard and the strip cover. mouth: the free room between the halves, with the band's top.
-- n: height of the strip. mode: "fill" (the default: the band fills the mouth), "same" (the band with its own
-- proportions, there may be room left), "next" (as "same", and what comes below the band follows until the mouth is full;
-- the program has to draw that much more: source.h).
function Lens.strip(band, mouth, n, mode)
    local a = mouth.w / band.w
    if n < 1 or n >= mouth.h or a <= 0 or a >= 1 then return nil end
    local self = setmetatable({ kind = "strip", band = band, mouth = mouth, n = n, a = a, mode = mode or "fill" }, Strip)
    self.q = 1 / mouth.h - 1 / band.h
    local all = band.h
    if self.mode == "next" then all = self:_down(mouth.h) end
    self.all = all
    self.bounds = { x = band.x, y = band.y, w = band.w, h = self.mode == "same" and min(mouth.h, math.ceil(self:_up(all))) or mouth.h }
    self.source = { x = band.x, y = band.y, w = band.w, h = all }
    return self
end

-- Rows below the band's top: how far down in the program is what is seen y rows down, and back. For "same" and "next"
-- every place keeps its proportions: s' = 1 / width, the integral of 1 / (A + B cos pi p).
function Strip:_down(y)
    if self.mode == "fill" then return y / (1 - self.q * y) end
    local r, n = sqrt_(self.a), self.n
    if y >= n then return n / r + (y - n) / self.a end
    return n * 2 / (pi * r) * atan(r * tan(pi * y / n / 2))
end

function Strip:_up(s)
    if self.mode == "fill" then return s / (1 + self.q * s) end
    local r, n = sqrt_(self.a), self.n
    if s >= n / r then return n + (s - n / r) * self.a end
    return n * 2 / pi * atan(tan(pi * r * s / n / 2) / r)
end

function Strip:_sides(y) -- y rows below the top
    local c, b, m = ramp(y / self.n), self.band, self.mouth
    return b.x + c * (m.x - b.x), b.x + b.w + c * (m.x + m.w - b.x - b.w)
end

function Strip:_free(y)
    local l, r = self:_sides(y - self.band.y)
    return { { l, r } }
end

function Strip:contains(x, y)
    local b = self.bounds
    if y < b.y or y >= b.y + b.h then return false end
    local l, r = self:_sides(y - b.y)
    return x >= l and x < r and self:_down(y - b.y) < self.all
end

function Strip:_back(x, y)
    local b = self.band
    local l, r = self:_sides(y - b.y)
    return b.x + b.w * (x - l) / (r - l), b.y + self:_down(y - b.y)
end

function Strip:toSource(x, y)
    if not self:contains(x, y) then return nil end
    return self:_back(x, y)
end

function Strip:toScreen(sx, sy)
    local s = self.source
    if sx < s.x or sx >= s.x + s.w or sy < s.y or sy >= s.y + s.h then return nil end
    local y = self:_up(sy - s.y)
    local l, r = self:_sides(y)
    return l + (r - l) * (sx - s.x) / s.w, s.y + y
end
Strip.scaleAt = measured

---------------------------------------------------------------- 4. around two halves that stand apart

local Pair = {}
Pair.__index = Pair

--- Two shapes, each with a lens of its own. A line half way between them parts the screen, so the two never
-- mix and each keeps its exact inverse. nil when they lie on each other.
function Lens.pair(a, b, screen, reach)
    local gx = max(b.x - a.x - a.w, a.x - b.x - b.w)
    local gy = max(b.y - a.y - a.h, a.y - b.y - b.h)
    if gx < 1 and gy < 1 then return nil end
    local function part(k, other)
        local s = { x = screen.x, y = screen.y, w = screen.w, h = screen.h }
        if gx >= gy then
            local line = k.x < other.x and k.x + k.w + gx / 2 or k.x - gx / 2
            if k.x < other.x then s.w = line - s.x else s.w, s.x = s.x + s.w - line, line end
        else
            local line = k.y < other.y and k.y + k.h + gy / 2 or k.y - gy / 2
            if k.y < other.y then s.h = line - s.y else s.h, s.y = s.y + s.h - line, line end
        end
        return Lens.hole(k, Lens.reachRect(k, s, reach))
    end
    local one, two = part(a, b), part(b, a)
    if not (one and two) then return nil end
    local o, u = one.bounds, two.bounds
    local x, y = floor(min(o.x, u.x)), floor(min(o.y, u.y))
    local bounds = { x = x, y = y, w = math.ceil(max(o.x + o.w, u.x + u.w)) - x, h = math.ceil(max(o.y + o.h, u.y + u.h)) - y }
    return setmetatable({ kind = "pair", one = one, two = two, bounds = bounds, source = bounds }, Pair)
end

local function within(r, x, y) return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h end

function Pair:contains(x, y)
    return within(self.bounds, x, y) and not within(self.one.shape, x, y) and not within(self.two.shape, x, y)
end

function Pair:_back(x, y)
    if within(self.one.bounds, x, y) then return self.one:_back(x, y) end
    if within(self.two.bounds, x, y) then return self.two:_back(x, y) end
    return x, y
end

function Pair:_free(y)
    local b = self.bounds
    return Lens.freeRows({ x = b.x, y = y, w = b.w, h = 1 }, { self.one.shape, self.two.shape })[1]
end

function Pair:toSource(x, y)
    if not self:contains(x, y) then return nil end
    if within(self.one.bounds, x, y) then return self.one:toSource(x, y) end
    if within(self.two.bounds, x, y) then return self.two:toSource(x, y) end
    return x, y
end

function Pair:toScreen(x, y)
    if not within(self.bounds, x, y) then return nil end
    if within(self.one.bounds, x, y) then return self.one:toScreen(x, y) end
    if within(self.two.bounds, x, y) then return self.two:toScreen(x, y) end
    return x, y
end
Pair.scaleAt = measured

---------------------------------------------------------------- the straight mappings as rectangles

--- A straight mapping (gap, rows, strip) as a list of { d = {x, y, w, h} on the screen, s = {x, y, w, h} in the source }, for
-- whoever can draw a picture again, moved and scaled, but cannot move its pixels (Android's screens, NativeWindows.kt).
-- Rows go together while their sides move less than `fine` pixels and the source less than half of one. nil for the bent ones.
function Lens.cells(map, fine)
    if not map or map.kind ~= "gap" and map.kind ~= "strip" then return nil end
    fine = fine or 1.5
    local b, out = map.bounds, {}
    local function pieces(y) return map.rows and map.rows[floor(y - map.band.y) + 1] or map:_free(y) end
    local function down(y) -- the source row at y, also at the last edge
        if map.kind == "strip" then return map.band.y + map:_down(y - map.band.y) end
        local t = y - map.band.y
        local i = min(floor(t), map.band.h - 1)
        return map.band.y + map.band.h * (map.above[i + 1] + (t - i) * map.weight[i + 1]) / map.total
    end
    local function same(p, q)
        if #p ~= #q then return false end
        for i = 1, #p do if abs(p[i][1] - q[i][1]) > fine or abs(p[i][2] - q[i][2]) > fine then return false end end
        return true
    end
    local y, last = b.y, b.y + b.h
    while y < last do
        local at, to = pieces(y + 0.5), y + 1
        while to < last and same(at, pieces(to + 0.5)) do
            local s0, s1 = down(y), down(to + 1) -- is it still a straight line from y to here?
            local half = floor((y + to + 1) / 2)
            if abs(down(half) - (s0 + (s1 - s0) * (half - y) / (to + 1 - y))) > 0.5 then break end
            to = to + 1
        end
        local s0, s1, whole, left = down(y), down(to), 0, 0
        local mid = pieces((y + to) / 2)
        for _, p in ipairs(mid) do whole = whole + p[2] - p[1] end
        for _, p in ipairs(mid) do
            local w = p[2] - p[1]
            if w > 0 and s1 > s0 then
                out[#out + 1] = { d = { x = p[1], y = y, w = w, h = to - y },
                    s = { x = map.band.x + map.band.w * left / whole, y = s0, w = map.band.w * w / whole, h = s1 - s0 } }
            end
            left = left + w
        end
        y = to
    end
    return out
end

---------------------------------------------------------------- the pointer's speed and its change of sides

--- The share of its speed that a pointer at source place (x, y), moving by (dx, dy), keeps. It is seen slower where
-- the picture is squeezed; where a place would be seen faster than normal, this holds it back. 1 when nothing is bent.
function Lens.pace(map, x, y, dx, dy)
    local way = sqrt(dx * dx + dy * dy)
    if way == 0 then return 1 end
    dx, dy = dx / way / 2, dy / way / 2
    local ax, ay = map:toScreen(x - dx, y - dy)
    local bx, by = map:toScreen(x + dx, y + dy)
    if not (ax and bx) then return 1 end
    local t = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) - 1 -- how much faster than normal
    if t <= 0 then return 1 elseif t >= 1 then return 1 / (1 + t) end
    return 1 - 1.25 * t * t + 0.75 * t * t * t -- joins both without a crease
end

--- One step of a critically damped spring, exact for any dt: the place p with speed v goes to `to`
-- without a jump in place or speed and without swinging past. 1 / w seconds is its time. One axis;
-- returns the new p and v.
function Lens.glide(p, v, to, dt, w)
    w = w or 18
    local d = p - to
    local b, fade = v + w * d, math.exp(-w * dt)
    return to + (d + b * dt) * fade, (v - w * b * dt) * fade
end

---------------------------------------------------------------- for a keyboard

--- The mapping for a keyboard as apps/kos/kbdplace.lua describes it: { mode, rect, gap, visible }.
-- mode "apart" with halves = { left, right }: the two halves were moved, each on its own.
-- screen: {x, y, w, h}. covered: rectangles inside the gap that hold something else (a touchpad, keys).
-- keep: rectangles that stay as they are around a floating keyboard.
-- nil when nothing is to be bent: a transparent keyboard (place.see_through), closed, docked with its own room, or no room left in the gap.
function Lens.forKeyboard(place, screen, covered, keep, reach)
    -- masih, 2026-12-26: either the keyboard is transparent or what it covers is shown elsewhere, never both.
    if place and place.see_through then return nil end
    local mode = place and place.mode
    if place and place.visible and mode == "apart" and place.halves then
        local a, b = place.halves[1], place.halves[2]
        -- still beside each other at both edges, as in split: the room between them is free
        if place.gap and place.rect and math.abs(a.y - b.y) < 1 and a.x <= screen.x + 1 and b.x + b.w >= screen.x + screen.w - 1 then mode = "split" end
    end
    if place and place.visible and mode == "apart" and place.halves then
        if place.smooth then return Lens.pair(place.halves[1], place.halves[2], screen, reach) end
        return Lens.rows(place.halves, screen)
    end
    if not (place and place.visible and place.rect) then return nil end
    local r = place.rect
    r = { x = r.x, y = r.y, w = r.w, h = r.h }
    if mode == "split" and place.gap then
        local g = place.gap
        local taken = { { x = r.x, y = r.y, w = g.x - r.x, h = r.h }, { x = g.x + g.w, y = r.y, w = r.x + r.w - g.x - g.w, h = r.h },
            { x = g.x, y = r.y, w = g.w, h = g.y - r.y }, { x = g.x, y = g.y + g.h, w = g.w, h = r.y + r.h - g.y - g.h } }
        -- masih, 2026-12-26: only what is covered gets small, straight, and nothing else on the screen changes.
        -- place.smooth: the bridge instead; the picture runs into the gap without a break and what is above it bends too.
        local bottom, open = g.y + g.h, g.y <= r.y
        for _, c in ipairs(covered or {}) do
            taken[#taken + 1] = c
            if c.w > 0 and c.h > 0 then
                if c.x > g.x or c.x + c.w < g.x + g.w or c.y + c.h < g.y + g.h then open = false end
                bottom = min(bottom, c.y)
            end
        end
        if place.seam and place.seam > 0 and open and bottom > r.y then -- the keyboard's uppermost rows hold no keys
            local map = Lens.strip(r, { x = g.x, y = r.y, w = g.w, h = bottom - r.y }, place.seam)
            if map then return map end
        end
        if place.smooth and open and bottom > r.y then
            local top = screen.y
            for _, k in ipairs(keep or {}) do if k.y < r.y then top = max(top, min(r.y, k.y + k.h)) end end
            local map = Lens.bridge(r, { x = g.x, y = r.y, w = g.w, h = bottom - r.y }, r.y - top)
            if map then return map end
        end
        return Lens.gap(r, Lens.freeRows(r, taken))
    elseif place.mode == "floating" or place.mode == "reach" then
        -- Straight here too: what it covers stands small beside it, each row in its own row. The hole with place.smooth, and
        -- when hardly any room is left beside the keyboard.
        return not place.smooth and Lens.beside(r, screen, keep) or Lens.hole(r, Lens.reachRect(r, screen, reach, keep))
    end
    return nil
end

return Lens
