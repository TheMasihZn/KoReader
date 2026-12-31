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

    Manifold.source(cx, cy, R, m, cut)      the map above; cut: the direction (radians) in which the two sides meet
    Manifold.at(map, x, y)                  { N, bits, leak } at a place of the screen, nil outside
    Manifold.line(map, axis, c)             at(t) -> x, y: the picture of u = c (axis "u") or v = c ("v")
    Manifold.circle(cx, cy, r)              at(t) -> x, y, t = length on it: the flat plane in polar coordinates, r whole quanta
    Manifold.dashes(at, from, to, period)   { {x0, y0, x1, y1}, ... }; as long as one another in the source: shorter = denser
    Manifold.shared(places, q, least)       { u = {...}, v = {...} }: the lines that at least `least` (2) places stand on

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
        local x0, y0 = at(from + i * p)
        local x1, y1 = at(from + (i + 0.5) * p)
        if x0 and x1 then out[#out + 1] = { x0, y0, x1, y1 } end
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
