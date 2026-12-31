--[[--
The manifold that a screen is packed on, and its grid, after masih's physics (2026-12-31: "it has to be exactly a manifold").

Two planes. In the SOURCE plane everything stands on whole quanta: that is where items are in line. The SCREEN shows its picture
through one map, and the grid is the picture of the lines u = n q and v = n q. Without a map both planes are the same.

    space        ds^2 = (rate / rate_inf)^2 (dx^2 + dy^2)       masih's line element (2.4), in one frame: dS = 0
    density      N = rate / rate_inf                            quanta on one quantum of the screen, along a line
    bits         S = log2 N = log2 |det J| / 2                  framal entropy of the place; J = d source / d screen
    leak         cos^2 of the angle at which the two families of lines cross; 0 = they are independent (1.4)

Equal square quanta fit only where this space has no curvature: laplace(ln N) = 0. So ln N is the potential of point sources in
the plane, and the only maps with square quanta and no leak are w(z) with a complex derivative:

    ln w'(z) = ln N + i theta                                   real part: entropy; imaginary part: the direction of the grid

One source: w = c + (R / m) ((z - c) / R)^m, 0 < m <= 1, N = (R / r)^(1 - m). Around it 2 pi (1 - m) is missing, and the lines
meet again only when that is a whole number of right angles: 4 m is whole, and c is a crossing of the grid.

A map is anything with toScreen(u, v) and toSource(x, y) that are each other's inverse and answer nil outside: nil itself (flat),
Manifold.source, and every map of apps/kos/lens.lua. Icons and letters take only their place from it and stay upright.

No line ever breaks (masih, 2026-12-31: everything has to be differentiable, and one can integrate it). Beside something that covers a part
of the screen the map is therefore the integral of a density that is smooth everywhere, also below the thing:

    U(x) = integral of rho from 0 to x      rho = N beside the shapes, EPS below them, joined by 1 / (1 + e^-t); U(width) = width
    b(y) = 1 in the rows of the shapes, 0 far from them, joined in the same way in ROOM pixels above and below
    u = x + b(y) (U(x) - x),  v = y          rows stay straight and in their place; du/dx > 0, so there is one way back

With softplus(t) = ln(1 + e^t) as the integral of 1 / (1 + e^-t), all of it is written in closed form and has every derivative. The price: the
lines pass below the shape (they are hidden, not cut), and what lies in its edges, a few pixels, is hidden with them.

    Manifold.beside(shapes, screen, room)   that map; nil when the shapes leave less than a tenth of the width
    Manifold.source(cx, cy, R, m, cut)      the map above; cut: the direction (radians) in which the two sides meet
    Manifold.centre(w, h, ink)              the centre of mass of a picture, ink(x, y) = how dark pixel x, y is (0 .. 1); nil if empty
    Manifold.place(map, u, v, cx, cy)       where the upper left corner of a picture with this centre goes, in whole pixels
    Manifold.at(map, x, y)                  { N, bits, leak } at a place of the screen, nil outside
    Manifold.line(map, axis, c)             at(t) -> x, y: the picture of u = c (axis "u") or v = c ("v")
    Manifold.circle(cx, cy, r)              at(t) -> x, y, t = length on it: the flat plane in polar coordinates, r whole quanta
    Manifold.dashes(at, from, to, period)   { {x0, y0, x1, y1}, ... }; as long as one another in the source: shorter = denser.
                                            Where the page is stretched they are halved until none is longer than on a flat page
    Manifold.shared(places, q, least)       { u = {...}, v = {...} }: the lines that at least `least` (2) places stand on

An icon is a point: all its mass, the ink, in its centre of mass, and that point stands on the crossing (masih, 2026-12-31). It is a
test particle: it follows the grid and does not bend it. Only what covers a part of the screen does.

Pure. Test: luajit tools/corridor/manifold_test.lua. Saved as functions/framalGrid.function: change both together.
]]

local Manifold = {}
local pi = math.pi

local Source = {}
Source.__index = Source

function Manifold.source(cx, cy, R, m, cut)
    assert(m > 0 and m <= 1 and R > 0)
    return setmetatable({ kind = "source", cx = cx, cy = cy, R = R, m = m, cut = cut or pi }, Source)
end

-- the direction as an angle from the middle, the way that does not pass the cut: -pi .. pi
function Source:_turn(a)
    local mid = self.cut - pi
    return (a - mid + pi) % (2 * pi) - pi, mid
end

function Source:toSource(x, y)
    local dx, dy = x - self.cx, y - self.cy
    local r = math.sqrt(dx * dx + dy * dy)
    if r == 0 then return self.cx, self.cy end
    local a, mid = self:_turn(math.atan2(dy, dx))
    local s = self.R / self.m * (r / self.R) ^ self.m
    a = mid + a * self.m
    return self.cx + s * math.cos(a), self.cy + s * math.sin(a)
end

function Source:toScreen(u, v)
    local du, dv = u - self.cx, v - self.cy
    local s = math.sqrt(du * du + dv * dv)
    if s == 0 then return self.cx, self.cy end
    local a, mid = self:_turn(math.atan2(dv, du))
    a = a / self.m
    if a < -pi - 1e-9 or a > pi + 1e-9 then return nil end -- the part of the plane that is missing
    local r = self.R * (s * self.m / self.R) ^ (1 / self.m)
    return self.cx + r * math.cos(mid + a), self.cy + r * math.sin(mid + a)
end

---------------------------------------------------------------- beside shapes, smooth everywhere

local Beside = {}
Beside.__index = Beside
Manifold.EPS = 0.01 -- how dense the source lies below a shape: never 0, or there is no way back
Manifold.EDGE = 1.5 -- pixels: how soft the edge of a shape is; its middle lies 2 of them inside
Manifold.ROOM = 80  -- pixels above and below a shape in which the lines come back

local function sigma(t) return t > 40 and 1 or t < -40 and 0 or 1 / (1 + math.exp(-t)) end
local function softplus(t) return t > 40 and t or t < -40 and 0 or math.log(1 + math.exp(t)) end

function Manifold.beside(shapes, screen, room)
    local e, free = Manifold.EDGE, screen.w
    local self = setmetatable({ kind = "beside", bounds = screen, source = screen, shapes = shapes, boxes = {} }, Beside)
    local top, bottom = math.huge, -math.huge
    for i, k in ipairs(shapes) do
        self.boxes[i] = { k.x - screen.x + 2 * e, k.x - screen.x + k.w - 2 * e }
        free = free - k.w
        top, bottom = math.min(top, k.y), math.max(bottom, k.y + k.h)
    end
    if free < screen.w / 10 then return nil end
    self.s = (room or Manifold.ROOM) / 12 -- b is 1 at the shape, and 0 at the end of the room, up to 1 / 400
    self.top, self.bottom = top - 6 * self.s, bottom + 6 * self.s
    local hidden = self:_hidden(screen.w)
    self.N = (screen.w - Manifold.EPS * hidden) / (screen.w - hidden)
    return self
end

-- how much of 0 .. x lies below the shapes, and its derivative
function Beside:_hidden(x)
    local e, sum, slope = Manifold.EDGE, 0, 0
    for _i, b in ipairs(self.boxes) do
        sum = sum + e * (softplus((x - b[1]) / e) - softplus((x - b[2]) / e) - softplus(-b[1] / e) + softplus(-b[2] / e))
        slope = slope + sigma((x - b[1]) / e) - sigma((x - b[2]) / e)
    end
    return sum, slope
end

function Beside:_bend(y) return sigma((y - self.top) / self.s) * sigma((self.bottom - y) / self.s) end

function Beside:_u(x, b) -- u and du/dx
    local hidden, slope = self:_hidden(x)
    local N, eps = self.N, Manifold.EPS
    return x + b * (N * (x - hidden) + eps * hidden - x), 1 - b + b * (N * (1 - slope) + eps * slope)
end

function Beside:contains(x, y)
    local o = self.bounds
    if x < o.x or x >= o.x + o.w or y < o.y or y >= o.y + o.h then return false end
    for _i, k in ipairs(self.shapes) do
        if x >= k.x and x < k.x + k.w and y >= k.y and y < k.y + k.h then return false end
    end
    return true
end

function Beside:toSource(x, y)
    local o = self.bounds
    return o.x + (self:_u(x - o.x, self:_bend(y))), y
end

-- Newton, held between two places that lie on both sides of the answer
function Beside:toScreen(u, v)
    local o, b = self.bounds, self:_bend(v)
    u = u - o.x
    if u < 0 or u > o.w then return nil end
    local lo, hi, x = 0, o.w, u
    for _ = 1, 80 do
        local at, slope = self:_u(x, b)
        if math.abs(at - u) < 1e-9 then break end
        if at < u then lo = x else hi = x end
        x = x - (at - u) / slope
        if x <= lo or x >= hi then x = (lo + hi) / 2 end
    end
    return o.x + x, v
end

function Manifold.at(map, x, y)
    if not map then return { N = 1, bits = 0, leak = 0 } end
    local h = 1e-3
    local u1, v1 = map:toSource(x - h, y)
    local u2, v2 = map:toSource(x + h, y)
    local u3, v3 = map:toSource(x, y - h)
    local u4, v4 = map:toSource(x, y + h)
    if not (u1 and u2 and u3 and u4) then return nil end
    local a, b, c, d = (u2 - u1) / 2 / h, (u4 - u3) / 2 / h, (v2 - v1) / 2 / h, (v4 - v3) / 2 / h
    local det = math.abs(a * d - b * c)
    -- the pictures of the two families of lines run along (d, -c) and (-b, a)
    local dot = -b * d - a * c
    return { N = math.sqrt(det), bits = math.log(det) / math.log(2) / 2, leak = dot * dot / ((d * d + c * c) * (a * a + b * b)) }
end

function Manifold.centre(w, h, ink)
    local mass, mx, my = 0, 0, 0
    for y = 0, h - 1 do for x = 0, w - 1 do
        local m = ink(x, y)
        mass, mx, my = mass + m, mx + m * (x + 0.5), my + m * (y + 0.5)
    end end
    if mass > 0 then return mx / mass, my / mass, mass end
end

function Manifold.place(map, u, v, cx, cy)
    local x, y = u, v
    if map then x, y = map:toScreen(u, v) end
    if x then return math.floor(x - cx + 0.5), math.floor(y - cy + 0.5) end
end

function Manifold.line(map, axis, c)
    return function(t)
        local u, v = t, c
        if axis == "u" then u, v = c, t end
        if not map then return u, v end
        return map:toScreen(u, v)
    end
end

function Manifold.circle(cx, cy, r)
    return function(t) return cx + r * math.cos(t / r), cy - r * math.sin(t / r) end
end

--- For a whole circle pass to = 2 pi r: the period is changed a little so that it closes.
function Manifold.dashes(at, from, to, period)
    local n = math.max(1, math.floor((to - from) / period + 0.5))
    local p, out = (to - from) / n, {}
    for i = 0, n - 1 do
        -- how long this period is on the screen, along the line
        local t, parts, long, x0, y0 = from + i * p, 1, 0, nil, nil
        for j = 0, 8 do
            local x, y = at(t + j * p / 8)
            if x and x0 then long = long + math.sqrt((x - x0) ^ 2 + (y - y0) ^ 2) end
            x0, y0 = x, y
        end
        while long >= 2 * parts * p and parts < 256 do parts = 2 * parts end
        for j = 0, parts - 1 do
            local ax, ay = at(t + j * p / parts)
            local bx, by = at(t + (j + 0.5) * p / parts)
            if ax and bx then out[#out + 1] = { ax, ay, bx, by } end
        end
    end
    return out
end

function Manifold.shared(places, q, least)
    local out = {}
    for axis, i in pairs{ u = 1, v = 2 } do
        local count, list = {}, {}
        for _i, p in ipairs(places) do
            local n = p[i] / q
            local whole = math.floor(n + 0.5)
            if math.abs(n - whole) < 1e-6 then count[whole] = (count[whole] or 0) + 1 end
        end
        for n, k in pairs(count) do if k >= (least or 2) then list[#list + 1] = n end end
        table.sort(list)
        out[axis] = list
    end
    return out
end

return Manifold
