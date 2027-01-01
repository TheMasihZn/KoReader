-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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

Lines that fall towards each other (masih, 2026-12-31, 11:03: they need not cross at right angles; bend the picture until it comes near the
formula, and where a derivative is 0 use the next one, with l'Hopital). Einstein's lens equation, source = image - ring^2 / image, made
smooth and closed below the shape. Each axis is first stretched to an endless line on which the shape is -1 .. 1, so the edges of the screen
stay where they are; s^6 = X^6 + Y^6 is the distance there, and

    beta(s) = K ln(1 + e^(z / K)) + EPS s g,   z = s - ring^2 g / s,   g = e^-(s / REACH)^6
    (X, Y) source = (X, Y) screen * beta(s) / s

In the middle beta / s is 0 / 0, and the first part has every derivative 0 there; l'Hopital leaves beta'(0) = EPS, so there is one way back.
The two families of lines are congruences: they fill the screen, never meet inside their own family, and crowd towards the ring.

    Manifold.gather(shapes, screen)         that map; several shapes must stand side by side; nil when there is no room at all
    Manifold.core(cx, cy, R, m, core)       one source with a soft middle: beta / r = (R / core)^(1 - m) (1 + (r / core)^2)^((m - 1) / 2).
                                            Far away N falls like Manifold.source's, no angle is missing, any m, smooth in c as well
    Manifold.soft(shapes, screen)           the softest map (masih, 11:15: "take the stress tensor and bring it to the softest state"); the one to use.
                                            The page is a sheet that takes the shape of least energy: integral of stiff (|grad u|^2 + |grad v|^2),
                                            so its stress T_ab = d_a u d_b u + d_a v d_b v - delta_ab |grad|^2 / 2 has no divergence. Below a shape
                                            the sheet is STIFF times stiffer. All lines share the bending, also those between two halves of a
                                            keyboard; the page slides along the edges of the screen. Shapes: {x, y, w, h} or round {cx, cy, r}.
                                            Computed on a mesh, cubic splines between: slope and second derivative have no jump.
    Manifold.stress(map, x, y)              T_xx, T_xy, T_yy and the energy |grad|^2 / 2 at a place (1 on a flat page)
    Manifold.arc(points)                    the circle on which a thumb turned; as a round shape its edge is the LAST LINE of the page (11:17)
    Manifold.along(arc, step, n)            places for controls on that line, within the thumb's reach
    Manifold.expand(shapes, screen, d)      shapes that stretch d further to every side until they meet something; d has no limit (11:15, 12:35)
    Manifold.fill(map, shape, q)            a shape that takes the empty room up to the nearest lines (11:18); places for its keys
    Manifold.key(at, edge, ...)             a key in that room: its centre and its scale, at most 1 (11:26)
    Manifold.plane(screen, cx, cy, ox, oy, px, py)  a plane endless in width and height, all of it on the screen (11:28); map:hold(u, v, x, y) rolls it;
                                            px, py: after this length it is back at zero (11:29)
    Manifold.space(screen, steps)           space bent by hand (12:35): map:pull(from, to, R) with one or two fingers; no limit, never folds;
                                            chain(soft, space) puts it over the grid; map.steps can be saved, {} = flat
    Manifold.chain(a, b)                    first a, then b: the endless plane, then the pinned things
    Manifold.beside(shapes, screen, room)   the map before: rows stay straight; nil when the shapes leave less than a tenth of the width
    Manifold.source(cx, cy, R, m, cut)      the map above; cut: the direction (radians) in which the two sides meet
    Manifold.centre(w, h, ink)              the centre of mass of a picture, ink(x, y) = how dark pixel x, y is (0 .. 1); nil if empty
    Manifold.place(map, u, v, cx, cy)       where the upper left corner of a picture with this centre goes, in whole pixels
    Manifold.scale(map, u, v, size)         how large an icon is there: its quantum against the normal one, at most 1; never deformed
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

---------------------------------------------------------------- lines that fall towards each other

local Gather = {}
Gather.__index = Gather
Manifold.SOFT = 0.05  -- how soft the ring around a shape is, in half sizes of the shape
Manifold.REACH = 3    -- how far its pull reaches, in half sizes
local P = 6           -- even: s^P is a polynomial, so everything stays smooth in the middle, where s itself is not
local RING2 = 2 ^ (2 / P) -- the ring s^2 = RING2 passes through the corners of the shape

-- One axis of a box from 0 to len as an endless line on which the shape a .. b is -1 .. 1. Where the shape touches an end of the box, that
-- end is 0, and the shape 0 .. 1 or -1 .. 0; touching both, the axis has no room (nil).
local function axis(a, b, len)
    if a < 1 and b > len - 1 then return nil end
    if a < 1 then
        local k = (len - b) / b
        return function(t) return k * t / (len - t) end, function(X) return len * X / (k + X) end
    elseif b > len - 1 then
        local k = a / (len - a)
        return function(t) return -k * (len - t) / t end, function(X) return len * k / (k - X) end
    end
    local la, lb = math.log(a / (len - a)), math.log(b / (len - b))
    local half, mid = (lb - la) / 2, (lb + la) / 2
    return function(t) return (math.log(t / (len - t)) - mid) / half end, function(X) return len / (1 + math.exp(-(X * half + mid))) end
end

-- source distance over distance, beta(s) / s, and d beta / ds. At s = 0 both parts are 0 / 0: l'Hopital gives beta'(0) = EPS.
local function pull(s)
    if s < 1e-3 then return Manifold.EPS, Manifold.EPS end
    local k, h = Manifold.SOFT, (s / Manifold.REACH) ^ P
    local g = math.exp(-h)
    local z = (s - RING2 * g / s) / k
    return Manifold.EPS * g + k * softplus(z) / s,
        Manifold.EPS * g * (1 - P * h) + sigma(z) * (1 + RING2 * g * (1 + P * h) / (s * s))
end

function Manifold.gather(shapes, screen)
    local list = {}
    for i, k in ipairs(shapes) do list[i] = k end
    table.sort(list, function(a, b) return a.x < b.x end)
    local self = setmetatable({ kind = "gather", bounds = screen, source = screen, shapes = shapes, parts = {} }, Gather)
    local from = screen.x
    for i, k in ipairs(list) do
        local after, to = list[i + 1], screen.x + screen.w
        if after then
            if after.x - k.x - k.w < 2 then return nil end
            to = (k.x + k.w + after.x) / 2
        end
        local part = { x = from, w = to - from }
        part.X, part.x_of = axis(k.x - from, k.x + k.w - from, part.w)
        part.Y, part.y_of = axis(k.y - screen.y, k.y + k.h - screen.y, screen.h)
        if not part.X and not part.Y then return nil end
        self.parts[i], from = part, to
    end
    return self
end

Gather.contains = Beside.contains

function Gather:_map(x, y, factor)
    local o = self.bounds
    if x < o.x or x > o.x + o.w or y < o.y or y > o.y + o.h then return nil end
    local part = self.parts[#self.parts]
    for _i, p in ipairs(self.parts) do if x < p.x + p.w then part = p break end end
    local tx, ty = x - part.x, y - o.y
    local X, Y = part.X and part.X(tx) or 0, part.Y and part.Y(ty) or 0
    local big = math.max(math.abs(X), math.abs(Y))
    if big > 4 * Manifold.REACH then return x, y end -- also the ends of an axis, which lie endlessly far away
    local s = big > 0 and big * ((X / big) ^ P + (Y / big) ^ P) ^ (1 / P) or 0
    local f = factor(s)
    return part.X and part.x + part.x_of(X * f) or x, part.Y and o.y + part.y_of(Y * f) or y
end

function Gather:toSource(x, y) return self:_map(x, y, pull) end

local function push(b) -- s / beta(s) for a given beta
    if b == 0 then return 1 / Manifold.EPS end
    local lo, hi = 0, b + 2 * Manifold.REACH
    local s = math.min(b + 1, hi)
    for _ = 1, 100 do
        local f, slope = pull(s)
        local off = f * s - b
        if math.abs(off) < 1e-13 * (1 + b) then break end
        if off < 0 then lo = s else hi = s end
        s = s - off / slope
        if s <= lo or s >= hi then s = (lo + hi) / 2 end
    end
    return s / b
end

function Gather:toScreen(u, v) return self:_map(u, v, push) end

---------------------------------------------------------------- the softest map: least energy

local Soft = {}
Soft.__index = Soft
Manifold.STIFF = nil -- how much stiffer the sheet is below a shape; nil: as often as the screen has pixels, so less than a pixel's worth stays there
Manifold.MESH = 120  -- parts of the width in which the sheet is computed

-- a x = b for the sheet; w and n are the stiffness of the links to the right and downwards, `fixed` says which places are held.
-- The stress of far places travels on coarser sheets (four places are one, seven times over), so 30 rounds do what 600 did: this also runs
-- where Lua is not compiled, and there every round counts (functions/touchGuard.function).
local function coarser(f) -- f: { nx, ny, e, s, d }: links to the right and down, and what holds a place in all
    local nx, ny = math.ceil(f.nx / 2), math.ceil(f.ny / 2)
    local e, s, d = {}, {}, {}
    for a = 1, nx * ny do e[a], s[a], d[a] = 0, 0, 0 end
    local a = 0
    for j = 0, f.ny - 1 do
        local row, odd = math.floor(j / 2) * nx, j % 2 == 1
        for i = 0, f.nx - 1 do
            a = a + 1
            local A = row + math.floor(i / 2) + 1
            local right, down = f.e[a], f.s[a]
            d[A] = d[A] + f.d[a]
            if i % 2 == 1 then e[A] = e[A] + right else d[A] = d[A] - 2 * right end
            if odd then s[A] = s[A] + down else d[A] = d[A] - 2 * down end
        end
    end
    return { nx = nx, ny = ny, e = e, s = s, d = d, x = {}, r = {} }
end

-- x = about A^-1 r on sheet k: down the sheets and up again, the same both ways
local function cycle(sheets, k, r, x)
    local f, nxt = sheets[k], sheets[k + 1]
    local nx, e, s, d = f.nx, f.e, f.s, f.d
    local n = nx * f.ny
    for a = 1, n do
        local sum = r[a]
        if a > 1 then sum = sum + e[a - 1] * x[a - 1] end
        if a > nx then sum = sum + s[a - nx] * x[a - nx] end
        x[a] = sum / d[a]
    end
    if nxt then
        local R, X, cx = nxt.r, nxt.x, nxt.nx
        for A = 1, cx * nxt.ny do R[A] = 0 end
        local a = 0
        for j = 0, f.ny - 1 do
            local row = math.floor(j / 2) * cx + 1
            for i = 0, nx - 1 do -- what is left after that first pass is only the pull from behind
                a = a + 1
                local left = 0
                if i < nx - 1 then left = e[a] * x[a + 1] end
                if a + nx <= n then left = left + s[a] * x[a + nx] end
                local A = row + math.floor(i / 2)
                R[A] = R[A] + left
            end
        end
        cycle(sheets, k + 1, R, X)
        a = 0
        for j = 0, f.ny - 1 do
            local row = math.floor(j / 2) * cx + 1
            for i = 0, nx - 1 do a = a + 1 x[a] = x[a] + 1.6 * X[row + math.floor(i / 2)] end
        end
    end
    for _ = 1, nxt and 1 or 8 do
        if not nxt then
            for a = 1, n do
                local sum = r[a]
                if a > 1 then sum = sum + e[a - 1] * x[a - 1] end
                if a < n then sum = sum + e[a] * x[a + 1] end
                if a > nx then sum = sum + s[a - nx] * x[a - nx] end
                if a + nx <= n then sum = sum + s[a] * x[a + nx] end
                x[a] = sum / d[a]
            end
        end
        for a = n, 1, -1 do
            local sum = r[a]
            if a > 1 then sum = sum + e[a - 1] * x[a - 1] end
            if a < n then sum = sum + e[a] * x[a + 1] end
            if a > nx then sum = sum + s[a - nx] * x[a - nx] end
            if a + nx <= n then sum = sum + s[a] * x[a + nx] end
            x[a] = sum / d[a]
        end
    end
end

local function relax(u, east, south, fixed, nx, ny)
    local n = nx * ny
    local e, s, d, r = {}, {}, {}, {}
    for a = 1, n do d[a], r[a] = 0, 0 end
    for j = 0, ny - 1 do for i = 1, nx do -- links between free places; a held one only holds
        local a = j * nx + i
        for q = 1, 2 do
            local b, k = q == 1 and i < nx and a + 1 or q == 2 and j < ny - 1 and a + nx, q == 1 and east[a] or south[a]
            local link = 0
            if b then
                local pull = k * (u[b] - u[a])
                if not fixed[a] then d[a], r[a] = d[a] + k, r[a] + pull end
                if not fixed[b] then d[b], r[b] = d[b] + k, r[b] - pull end
                if not (fixed[a] or fixed[b]) then link = k end
            end
            if q == 1 then e[a] = link else s[a] = link end
        end
    end end
    for a = 1, n do if fixed[a] then d[a] = 1 end end
    local sheets = { { nx = nx, ny = ny, e = e, s = s, d = d } }
    while #sheets < 8 and sheets[#sheets].nx * sheets[#sheets].ny > 24 do sheets[#sheets + 1] = coarser(sheets[#sheets]) end
    local z, p, Ap = {}, {}, {}
    cycle(sheets, 1, r, z)
    local rz = 0
    for a = 1, n do p[a] = z[a] rz = rz + r[a] * z[a] end
    local first, steps = rz, 0
    while rz > 1e-16 * first and rz > 1e-20 and steps < 400 do
        local pAp = 0
        for a = 1, n do
            local sum = d[a] * p[a]
            if a > 1 then sum = sum - e[a - 1] * p[a - 1] end
            if a < n then sum = sum - e[a] * p[a + 1] end
            if a > nx then sum = sum - s[a - nx] * p[a - nx] end
            if a + nx <= n then sum = sum - s[a] * p[a + nx] end
            Ap[a] = sum
            pAp = pAp + p[a] * sum
        end
        local k, new = rz / pAp, 0
        for a = 1, n do u[a], r[a] = u[a] + k * p[a], r[a] - k * Ap[a] end
        cycle(sheets, 1, r, z)
        for a = 1, n do new = new + r[a] * z[a] end
        k = new / rz
        for a = 1, n do p[a] = z[a] + k * p[a] end
        rz, steps = new, steps + 1
    end
    return steps
end

-- `from`: nothing is solved. true: the sheet is flat; { u =, v =, frame = } of an earlier one: as that was. Its stress then goes with :sweep(n).
function Manifold.soft(shapes, screen, from, mesh)
    local W, H = screen.w, screen.h
    local nx = (mesh or Manifold.MESH) + 1
    local hx = W / (nx - 1)
    local ny = math.floor(H / hx + 0.5) + 1
    local hy, e, C = H / (ny - 1), hx / 2, math.log(Manifold.STIFF or math.max(W, H))
    local boxes = {}
    for i, k in ipairs(shapes) do
        if k.r then boxes[i] = { r = k.r, cx = k.cx - screen.x, cy = k.cy - screen.y } goto next end
        local a, b, c, d = k.x - screen.x, k.x - screen.x + k.w, k.y - screen.y, k.y - screen.y + k.h
        boxes[i] = { a < 1 and -W or a, b > W - 1 and 2 * W or b, c < 1 and -H or c, d > H - 1 and 2 * H or d }
        ::next::
    end
    local function part(b, x, y)
        return b.r and sigma((b.r - math.sqrt((x - b.cx) ^ 2 + (y - b.cy) ^ 2)) / e)
            or sigma((x - b[1]) / e) * sigma((b[2] - x) / e) * sigma((y - b[3]) / e) * sigma((b[4] - y) / e)
    end
    local function stiff(x, y)
        local s = 0
        for _i, b in ipairs(boxes) do s = math.max(s, part(b, x, y)) end
        return math.exp(C * s)
    end
    local u, v, east, south, fu, fv = {}, {}, {}, {}, {}, {}
    for j = 0, ny - 1 do for i = 1, nx do
        local a, x, y = j * nx + i, (i - 1) * hx, j * hy
        u[a], v[a] = x, y
        -- the edges of the screen slide along themselves: only the way out is closed
        fu[a], fv[a] = i == 1 or i == nx, j == 0 or j == ny - 1
        east[a] = stiff(x + hx / 2, y) * hy / hx * ((j == 0 or j == ny - 1) and 0.5 or 1)
        south[a] = stiff(x, y + hy / 2) * hx / hy * ((i == 1 or i == nx) and 0.5 or 1)
    end end
    if type(from) == "table" then for i = 1, nx * ny do u[i], v[i] = from.u[i], from.v[i] end end
    local steps = from and 0 or math.max(relax(u, east, south, fu, nx, ny), relax(v, east, south, fv, nx, ny))
    return setmetatable({ frame = type(from) == "table" and from.frame or 0, left = from and math.max(W, H) or 0,
        links = from and function() -- what a sweep needs: the weights of the four neighbours, and the shapes that are held nowhere
            local w, heavy = {}, {}
            local function pulls(a)
                local i, j = (a - 1) % nx, math.floor((a - 1) / nx)
                return i > 0 and east[a - 1] or 0, i < nx - 1 and east[a] or 0, j > 0 and south[a - nx] or 0, j < ny - 1 and south[a] or 0
            end
            for a = 1, nx * ny do
                local l, r, t, b = pulls(a)
                local d = l + r + t + b
                w[4 * a - 3], w[4 * a - 2], w[4 * a - 1], w[4 * a] = l / d, r / d, t / d, b / d
            end
            for _i, box in ipairs(boxes) do
                local on, places, pairs_, K = {}, {}, {}, 0
                for a = 1, nx * ny do
                    if part(box, (a - 1) % nx * hx, math.floor((a - 1) / nx) * hy) * C > 0.2 then on[a] = true places[#places + 1] = a end
                end
                for _j, a in ipairs(places) do
                    local k = { pulls(a) }
                    for q, b in ipairs{ a - 1, a + 1, a - nx, a + nx } do
                        if k[q] > 0 and not on[b] then pairs_[#pairs_ + 1] = { a, b, k[q] } K = K + k[q] end
                    end
                end
                for _j, f in ipairs{ { u, fu }, { v, fv } } do
                    local held = K == 0
                    for _k, a in ipairs(places) do held = held or f[2][a] end
                    if not held then heavy[#heavy + 1] = { f[1], places, pairs_, K } end
                end
            end
            return w, heavy, fu, fv
        end, kind = "soft", bounds = screen, source = screen, shapes = shapes, steps = steps,
        u = u, v = v, nx = nx, ny = ny, hx = hx, hy = hy }, Soft)
end

--- The sheet of Manifold.soft whose places u, v are known already (kept by WallMap.bend); nil when they are of another mesh.
function Manifold.known(shapes, screen, u, v)
    local nx = Manifold.MESH + 1
    local hx = screen.w / (nx - 1)
    local ny = math.floor(screen.h / hx + 0.5) + 1
    if #u ~= nx * ny or #v ~= nx * ny then return end
    return setmetatable({ frame = 0, left = 0, kind = "soft", bounds = screen, source = screen, shapes = shapes, u = u, v = v,
        nx = nx, ny = ny, hx = hx, hy = screen.h / (ny - 1) }, Soft)
end

--- n frames: in each, every place goes to the mean of its four neighbours, weighted with the stiffness between them (every second place, then
-- the others); a shape that is held nowhere goes as one body to where the pulls on it balance. It never ends by itself: self.left, in pixels, is
-- the most that is still to go. Stress walks through the screen, so 5 sigma (left = 5.7e-7 of the screen) needs about 1.85 (max nx, ny)^2 frames.
function Soft:sweep(n)
    if not self.w then self.w, self.heavy, self.fu, self.fv = self.links() end
    local u, v, w, fu, fv, nx, ny, abs = self.u, self.v, self.w, self.fu, self.fv, self.nx, self.ny, math.abs
    local most = 0
    for _ = 1, n do
        most = 0
        for odd = 0, 1 do for j = 0, ny - 1 do for i = (j + odd) % 2, nx - 1, 2 do
            local a = j * nx + i + 1
            local l, r, t, b = i > 0 and a - 1 or a, i < nx - 1 and a + 1 or a, j > 0 and a - nx or a, j < ny - 1 and a + nx or a
            local A, B, C, D = w[4 * a - 3], w[4 * a - 2], w[4 * a - 1], w[4 * a]
            if not fu[a] then
                local x = A * u[l] + B * u[r] + C * u[t] + D * u[b]
                local d = abs(x - u[a])
                if d > most then most = d end
                u[a] = x
            end
            if not fv[a] then
                local x = A * v[l] + B * v[r] + C * v[t] + D * v[b]
                local d = abs(x - v[a])
                if d > most then most = d end
                v[a] = x
            end
        end end end
        for _i, h in ipairs(self.heavy) do
            local X, F = h[1], 0
            for _j, p in ipairs(h[3]) do F = F + p[3] * (X[p[2]] - X[p[1]]) end
            F = F / h[4]
            for _j, a in ipairs(h[2]) do X[a] = X[a] + F end
            most = math.max(most, abs(F))
        end
    end
    -- the slowest wave, a quarter of it as long as the screen, loses this part of itself in a frame
    self.left = math.min(self.left, most / (1 - math.cos(math.pi / 2 / math.max(nx, ny)) ^ 2))
    self.frame = self.frame + n
    return self
end

--- 5 sigma: the share 5.7e-7 of the longer side of the screen is still to go; on 2400 pixels 0.0014 of one
function Soft:relaxed() return self.left <= 5.7330314e-7 * math.max(self.bounds.w, self.bounds.h) end

--- Where four cells of the grid meet, one every q pixels of the page: { { x, y, rank }, … } on the screen, the coarser grid first (rank: how
-- often both numbers of a crossing, counted from the middle, can be halved). No place is searched for, so it is quick. Then Manifold.dots.
function Soft:crossings(q)
    local out, nx, ny, hx, hy, o, floor = {}, self.nx, self.ny, self.hx, self.hy, self.bounds, math.floor
    local middle, seen, near = floor(o.w / q / 2), {}, 1e-6 -- a crossing on the border of two cells of the mesh belongs to both, and counts once
    for j = 0, ny - 2 do for i = 0, nx - 2 do
        local at = j * nx + i + 1
        local function cell(f)
            local p, r, s, t = f[at], f[at + 1], f[at + nx + 1], f[at + nx]
            return (p + r + s + t) / 4, (r - p + s - t) / 2, (t - p + s - r) / 2
        end
        local mu, a, b = cell(self.u)
        local mv, c, d = cell(self.v)
        local det, su, sv = a * d - b * c, (math.abs(a) + math.abs(b)) / 2, (math.abs(c) + math.abs(d)) / 2
        if det > 0 then
            for m = math.ceil((mu - su) / q - near), floor((mu + su) / q + near) do for n = math.ceil((mv - sv) / q - near), floor((mv + sv) / q + near) do
                local e, f = m * q - mu, n * q - mv
                local x, y = (d * e - b * f) / det + 0.5, (a * f - c * e) / det + 0.5
                if x >= -near and x <= 1 + near and y >= -near and y <= 1 + near and m > 0 and n > 0 and m * q < o.w and n * q < o.h and not seen[m * 65536 + n] then
                    seen[m * 65536 + n] = true
                    out[#out + 1] = { o.x + (i + x) * hx, o.y + (j + y) * hy, Manifold.rank(m - middle, n) }
                end
            end end
        end
    end end
    table.sort(out, function(p, r) if p[3] ~= r[3] then return p[3] > r[3] end if p[2] ~= r[2] then return p[2] < r[2] end return p[1] < r[1] end)
    return out
end

function Manifold.rank(i, j)
    local k = 0
    while k < 8 and i % 2 == 0 and j % 2 == 0 do i, j, k = i / 2, j / 2, k + 1 end
    return k
end

--- The grid is not drawn as lines but as one dot where four cells meet (masih, 2026-12-31). Which of the places P = { { x, y }, … } are seen, the
-- more important first: none nearer than D to one that is seen already, none nearer than D to the edge of a thing { x, y, half its size }.
-- D = 9 dp everywhere, the smallest letter that can be read.
function Manifold.dots(P, D, things)
    local out, cells, floor = {}, {}, math.floor
    for _i, p in ipairs(P) do
        local x, y, free = p[1], p[2], true
        for _j, t in ipairs(things or {}) do
            local a, b = math.max(0, math.abs(x - t[1]) - t[3]), math.max(0, math.abs(y - t[2]) - t[3])
            if a * a + b * b < D * D then free = false break end
        end
        local cx, cy = floor(x / D), floor(y / D)
        for i = cx - 1, cx + 1 do for j = cy - 1, cy + 1 do
            for _k, o in ipairs(free and cells[i * 65536 + j] or {}) do free = free and (o[1] - x) ^ 2 + (o[2] - y) ^ 2 >= D * D end
        end end
        if free then
            local k = cx * 65536 + cy
            cells[k] = cells[k] or {}
            table.insert(cells[k], p)
            out[#out + 1] = p
        end
    end
    return out
end

--- Circles whose areas are to each other as the shares (0 to 1, of the whole), on crossings of the grid q, none over another, the largest nearest
-- to the hand (hand = { x, y }). All together get 0.6 of the room when the shares are 1, less if they do not fit; none is smaller than `least`.
function Manifold.pack(shares, screen, q, hand, least)
    local order, places, k = {}, {}, 0.6
    for i in ipairs(shares) do order[i] = i end
    table.sort(order, function(a, b) return shares[a] > shares[b] or shares[a] == shares[b] and a < b end)
    for x = q, screen.w - q / 2, q do for y = q, screen.h - q / 2, q do places[#places + 1] = { x = screen.x + x, y = screen.y + y } end end
    local function far(p) return (p.x - hand.x) ^ 2 + (p.y - hand.y) ^ 2 end
    table.sort(places, function(a, b) local d, e = far(a), far(b) return d < e or d == e and (a.x < b.x or a.x == b.x and a.y < b.y) end)
    for _ = 1, 40 do
        local out, done = {}, 0
        for _i, n in ipairs(order) do
            local rad = math.max(least, math.sqrt(k * shares[n] * screen.w * screen.h / math.pi))
            for _j, p in ipairs(places) do
                local free = p.x - rad >= screen.x and p.y - rad >= screen.y and p.x + rad <= screen.x + screen.w and p.y + rad <= screen.y + screen.h
                for _m, c in pairs(out) do free = free and (c.cx - p.x) ^ 2 + (c.cy - p.y) ^ 2 >= (c.r + rad + q / 4) ^ 2 end
                if free then out[n], done = { cx = p.x, cy = p.y, r = rad }, done + 1 break end
            end
        end
        if done == #shares then return out end
        k = k * 0.9
    end
    return {}
end

function Soft:contains(x, y)
    local o = self.bounds
    if x < o.x or x >= o.x + o.w or y < o.y or y >= o.y + o.h then return false end
    for _i, k in ipairs(self.shapes) do
        if k.r then
            if (x - k.cx) ^ 2 + (y - k.cy) ^ 2 < k.r ^ 2 then return false end
        elseif x >= k.x and x < k.x + k.w and y >= k.y and y < k.y + k.h then return false end
    end
    return true
end

-- the values between the places of the mesh, by cubic B-splines: slope and second derivative are continuous. Also d/dx and d/dy.
local function weights(t)
    local s = 1 - t
    return s * s * s / 6, (3 * t * t * t - 6 * t * t + 4) / 6, (3 * s * s * s - 6 * s * s + 4) / 6, t * t * t / 6,
        -s * s / 2, (3 * t * t - 4 * t) / 2, (4 * s - 3 * s * s) / 2, t * t / 2
end

function Soft:_at(x, y)
    local nx, ny, U, V = self.nx, self.ny, self.u, self.v
    local i = math.max(0, math.min(nx - 2, math.floor(x / self.hx)))
    local j = math.max(0, math.min(ny - 2, math.floor(y / self.hy)))
    local X, dX, Y, dY = {}, {}, {}, {}
    X[1], X[2], X[3], X[4], dX[1], dX[2], dX[3], dX[4] = weights(x / self.hx - i)
    Y[1], Y[2], Y[3], Y[4], dY[1], dY[2], dY[3], dY[4] = weights(y / self.hy - j)
    local u, ux, uy, v, vx, vy = 0, 0, 0, 0, 0, 0
    for l = 1, 4 do
        local m = j + l - 2
        local mm = m < 0 and -m or m > ny - 1 and 2 * (ny - 1) - m or m -- behind an edge: its mirror image
        for k = 1, 4 do
            local n = i + k - 2
            local nn = n < 0 and -n or n > nx - 1 and 2 * (nx - 1) - n or n
            local a = mm * nx + nn + 1
            local uu, vv = U[a], V[a]
            if n < 0 then uu = -uu elseif n > nx - 1 then uu = 2 * self.bounds.w - uu end
            if m < 0 then vv = -vv elseif m > ny - 1 then vv = 2 * self.bounds.h - vv end
            local w, wx, wy = X[k] * Y[l], dX[k] * Y[l] / self.hx, X[k] * dY[l] / self.hy
            u, ux, uy, v, vx, vy = u + w * uu, ux + wx * uu, uy + wy * uu, v + w * vv, vx + wx * vv, vy + wy * vv
        end
    end
    return u, v, ux, uy, vx, vy
end

function Soft:toSource(x, y)
    local o = self.bounds
    x, y = x - o.x, y - o.y
    if x < 0 or y < 0 or x > o.w or y > o.h then return nil end
    local u, v = self:_at(x, y)
    return o.x + u, o.y + v
end

-- Newton in the plane, from the nearest place of the mesh, with shorter steps where a whole one does not come nearer
function Soft:toScreen(u, v)
    local o = self.bounds
    u, v = u - o.x, v - o.y
    if u < 0 or v < 0 or u > o.w or v > o.h then return nil end
    local best, x, y = math.huge, 0, 0
    for a = 1, self.nx * self.ny do
        local d = (self.u[a] - u) ^ 2 + (self.v[a] - v) ^ 2
        if d < best then best, x, y = d, (a - 1) % self.nx * self.hx, math.floor((a - 1) / self.nx) * self.hy end
    end
    local pu, pv, a, b, c, d = self:_at(x, y)
    local off = (pu - u) ^ 2 + (pv - v) ^ 2
    for _ = 1, 60 do
        if off < 1e-18 then break end
        local det = a * d - b * c
        local dx, dy = (d * (pu - u) - b * (pv - v)) / det, (a * (pv - v) - c * (pu - u)) / det
        local step, done = 1, true
        for _j = 1, 30 do
            local x2, y2 = math.max(0, math.min(o.w, x - step * dx)), math.max(0, math.min(o.h, y - step * dy))
            local u2, v2, a2, b2, c2, d2 = self:_at(x2, y2)
            local off2 = (u2 - u) ^ 2 + (v2 - v) ^ 2
            if off2 < off then
                x, y, pu, pv, a, b, c, d, off, done = x2, y2, u2, v2, a2, b2, c2, d2, off2, false
                break
            end
            step = step / 2
        end
        if done then break end
    end
    return o.x + x, o.y + y
end

--- The stress of the sheet at a place of the screen: xx, xy, yy, and its energy. T = sum over u, v of (d_a u d_b u - delta_ab |grad u|^2 / 2).
function Manifold.stress(map, x, y)
    local h = 1e-3
    local u1, v1 = map:toSource(x - h, y)
    local u2, v2 = map:toSource(x + h, y)
    local u3, v3 = map:toSource(x, y - h)
    local u4, v4 = map:toSource(x, y + h)
    if not (u1 and u2 and u3 and u4) then return nil end
    local a, b, c, d = (u2 - u1) / 2 / h, (u4 - u3) / 2 / h, (v2 - v1) / 2 / h, (v4 - v3) / 2 / h
    local xx, yy = a * a + c * c, b * b + d * d
    return (xx - yy) / 2, a * b + c * d, (yy - xx) / 2, (xx + yy) / 2
end

--- The circle on which a thumb turned while the hand held still, from the places it touched ({ {x, y}, ... }), or nil when they are no arc.
-- Returns { cx, cy, r, from, to }: from .. to are the directions it reached. As a shape of Manifold.soft its edge is the last line of the page.
function Manifold.arc(points)
    local n, mx, my = #points, 0, 0
    if n < 5 then return nil end
    for _i, p in ipairs(points) do mx, my = mx + p[1] / n, my + p[2] / n end
    local xx, xy, yy, xz, yz, zz = 0, 0, 0, 0, 0, 0
    for _i, p in ipairs(points) do
        local x, y = p[1] - mx, p[2] - my
        local z = x * x + y * y
        xx, xy, yy, xz, yz, zz = xx + x * x / n, xy + x * y / n, yy + y * y / n, xz + x * z / n, yz + y * z / n, zz + z / n
    end
    local det = xx * yy - xy * xy
    if det < 1e-4 * zz * zz then return nil end -- a straight line
    local a, b = (yy * xz - xy * yz) / det / 2, (xx * yz - xy * xz) / det / 2
    local r = math.sqrt(a * a + b * b + zz)
    for _ = 1, 20 do -- from the quick answer to the least distance from the circle
        local sx, sy, sr = 0, 0, 0
        for _i, p in ipairs(points) do
            local x, y = p[1] - mx - a, p[2] - my - b
            local d = math.sqrt(x * x + y * y)
            sx, sy, sr = sx + x / d / n, sy + y / d / n, sr + d / n
        end
        a, b, r = -sr * sx, -sr * sy, sr
    end
    local cx, cy = mx + a, my + b
    local mid, from, to = math.atan2(-b, -a), 0, 0
    for _i, p in ipairs(points) do
        local t = (math.atan2(p[2] - cy, p[1] - cx) - mid + pi) % (2 * pi) - pi
        from, to = math.min(from, t), math.max(to, t)
    end
    return { cx = cx, cy = cy, r = r, from = mid + from, to = mid + to }
end

--- Places for controls on the last line, `step` apart, as many of n as the thumb reached, around the middle of its way: { {x, y}, ... }
function Manifold.along(arc, step, n)
    local a = 2 * math.asin(math.min(1, step / 2 / arc.r))
    n = math.min(n, math.floor((arc.to - arc.from) / a + 1e-9) + 1)
    local out, mid = {}, (arc.from + arc.to) / 2
    for i = 1, n do
        local t = mid + (i - (n + 1) / 2) * a
        out[i] = { arc.cx + arc.r * math.cos(t), arc.cy + arc.r * math.sin(t) }
    end
    return out
end

--- Shapes that stretch: every side goes d further out until it meets something, another shape (half way) or the edge of the screen.
-- d has no limit of its own (masih, 2026-12-31, 12:35: no artificial limits, only the device's own).
-- Returns the new shapes and key(i, x, y): where a key of shape i whose centre was at x, y stands now.
function Manifold.expand(shapes, screen, d)
    local out = {}
    local function meet(a, b, c, e) return a < e and c < b end
    for i, k in ipairs(shapes) do
        local l, r, t, b = screen.x, screen.x + screen.w, screen.y, screen.y + screen.h
        for _i, o in ipairs(shapes) do if o ~= k then
            if meet(k.y - d, k.y + k.h + d, o.y - d, o.y + o.h + d) then
                if o.x + o.w <= k.x then l = math.max(l, (o.x + o.w + k.x) / 2) end
                if o.x >= k.x + k.w then r = math.min(r, (k.x + k.w + o.x) / 2) end
            end
            if meet(k.x, k.x + k.w, o.x, o.x + o.w) then
                if o.y + o.h <= k.y then t = math.max(t, (o.y + o.h + k.y) / 2) end
                if o.y >= k.y + k.h then b = math.min(b, (k.y + k.h + o.y) / 2) end
            end
        end end
        local x, y = math.max(l, k.x - d), math.max(t, k.y - d)
        out[i] = { x = x, y = y, w = math.min(r, k.x + k.w + d) - x, h = math.min(b, k.y + k.h + d) - y }
    end
    return out, function(i, x, y)
        local k, o = shapes[i], out[i]
        return o.x + (x - k.x) * o.w / k.w, o.y + (y - k.y) * o.h / k.h
    end
end

--- A shape that takes the empty room around it: its edge becomes the nearest lines of the grid (masih, 2026-12-31).
-- A shape hides one point of the source, so it lies in one cell of the grid; the picture of that cell is the shape's own room.
-- Returns at(s, t) -> x, y for s, t in 0 .. 1: evenly between the lines left and right, above and below;
-- the edge as a closed way { {x, y}, ... }; and the lines { u0, u1, v0, v1 }.
function Manifold.fill(map, shape, q)
    local o = map.bounds
    local function mid(a, w, from, len) -- at an edge of the screen the shape lies on that edge
        if a <= from + 1 and a + w >= from + len - 1 then return nil end
        return a <= from + 1 and from or a + w >= from + len - 1 and from + len or a + w / 2
    end
    local mx, my = mid(shape.x, shape.w, o.x, o.w), mid(shape.y, shape.h, o.y, o.h)
    local u, v = map:toSource(mx or shape.x + shape.w / 2, my or shape.y + shape.h / 2)
    local function between(c, from, len, all)
        if all then return from, from + len end
        local n = (c - from) / q
        -- a line that passes below the shape itself is no edge
        return math.max(from, from + q * math.ceil(n - 1.25)), math.min(from + len, from + q * math.floor(n + 1.25))
    end
    local u0, u1 = between(u, o.x, o.w, not mx)
    local v0, v1 = between(v, o.y, o.h, not my)
    local n = 64
    local function side(ax, ay, bx, by)
        local x, y = {}, {}
        for i = 0, n do x[i], y[i] = map:toScreen(ax + (bx - ax) * i / n, ay + (by - ay) * i / n) end
        return x, y
    end
    local function on(x, y, c) -- the y of a line at the place x = c, or at its nearer end
        if c <= x[0] then return y[0] end
        for i = 1, n do
            if c <= x[i] then return y[i - 1] + (y[i] - y[i - 1]) * (c - x[i - 1]) / (x[i] - x[i - 1]) end
        end
        return y[n]
    end
    local tx, ty = side(u0, v0, u1, v0)
    local bx, by = side(u0, v1, u1, v1)
    local lx, ly = side(u0, v0, u0, v1)
    local rx, ry = side(u1, v0, u1, v1)
    local edge = {}
    for i = 0, n - 1 do edge[#edge + 1] = { tx[i], ty[i] } end
    for i = 0, n - 1 do edge[#edge + 1] = { rx[i], ry[i] } end
    for i = n, 1, -1 do edge[#edge + 1] = { bx[i], by[i] } end
    for i = n, 1, -1 do edge[#edge + 1] = { lx[i], ly[i] } end
    return function(s, t)
        local x, y = shape.x + s * shape.w, shape.y + t * shape.h
        for _ = 1, 8 do
            local a, b = on(ly, lx, y), on(ry, rx, y)
            x = a + s * (b - a)
            a, b = on(tx, ty, x), on(bx, by, x)
            y = a + t * (b - a)
        end
        return x, y
    end, edge, { u0, u1, v0, v1 }
end

--- A key in that room (masih, 2026-12-31, 11:26: keys follow the rule of the icons): column i of `cols`, row j of `rows` (from 1), w * h its normal
-- size, pw * ph the normal distance of two keys. Returns its centre and its scale: how much the room around it is squeezed, at most 1, and
-- small enough that the whole key lies inside the edge.
function Manifold.key(at, edge, i, j, cols, rows, w, h, pw, ph)
    local s, t, ds, dt = (i - 0.5) / cols, (j - 0.5) / rows, 0.5 / cols, 0.5 / rows
    local x, y = at(s, t)
    local ax, ay = at(s - ds, t) local bx, by = at(s + ds, t)
    local cx, cy = at(s, t - dt) local dx, dy = at(s, t + dt)
    local k = math.min(1, math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) / pw, math.sqrt((dx - cx) ^ 2 + (dy - cy) ^ 2) / ph)
    local function inside(px, py)
        local c = false
        for e = 1, #edge do
            local a, b = edge[e], edge[e % #edge + 1]
            if (a[2] > py) ~= (b[2] > py) and px < (b[1] - a[1]) * (py - a[2]) / (b[2] - a[2]) + a[1] then c = not c end
        end
        return c
    end
    -- the largest key that fits: it may first move towards the middle of the room, as far as its row leaves free
    local way = t < 0.5 and 1 or t > 0.5 and -1 or 0
    for _ = 1, 60 do
        local a, b, free = k * w / 2, k * h / 2, math.max(0, ph - k * h) * 0.9
        for m = 0, 4 do
            local c = y + way * free * m / 4
            if inside(x - a, c - b) and inside(x + a, c - b) and inside(x - a, c + b) and inside(x + a, c + b) then return x, c, k end
        end
        k = k * 0.95
    end
    return x, y, k
end

---------------------------------------------------------------- space bent by hand

-- A finger holds a place and takes it along; everything else moves as little as it can and stays smooth (a Gaussian of reach R). Made of small
-- steps, each of which can be undone, so however far one pulls no line breaks, folds or crosses: there is no limit in it (masih, 12:35). The
-- edges of the screen are mirrors: what lies on them slides along them, nothing leaves the screen. Same as tools/space/space.mjs.
-- A step = { R, x, y, ax, ay [, x, y, ax, ay of a second finger] } in pixels from the screen's corner: plain numbers, so it can be saved.
local Space = {}
Space.__index = Space

function Manifold.space(screen, steps)
    return setmetatable({ kind = "space", bounds = screen, steps = steps or {} }, Space)
end

local function mirrored(x, p, L, R, sign)
    local sum, far = 0, math.ceil(3 * R / L) + 1
    for n = -far, far do
        local a, b = (x - p - 2 * n * L) / R, (x + p - 2 * n * L) / R
        if a < 6 and a > -6 then sum = sum + math.exp(-a * a / 2) end
        if b < 6 and b > -6 then sum = sum + sign * math.exp(-b * b / 2) end
    end
    return sum
end

function Space:_k(x, y, p, q, R, along) -- how much of a movement along x (or y) at p, q arrives at x, y
    return mirrored(x, p, self.bounds.w, R, along and -1 or 1) * mirrored(y, q, self.bounds.h, R, along and 1 or -1)
end

local function away(x, p, L, R) -- how far x is from a lens at p and from its mirror images, each weighted with its bell curve
    local sum, far = 0, math.ceil(3 * R / L) + 1
    for n = -far, far do
        local a, b = (x - p - 2 * n * L) / R, (x + p - 2 * n * L) / R
        if a < 6 and a > -6 then sum = sum + R * a * math.exp(-a * a / 2) end
        if b < 6 and b > -6 then sum = sum + R * b * math.exp(-b * b / 2) end
    end
    return sum
end

-- a step is { R, x, y, ax, ay (, x, y, ax, ay) }, a pull, or { R, x, y, a }, a lens: everything goes away from x, y by a times its distance
function Space:_go(s, x, y)
    if #s == 4 then
        local w, h, R = self.bounds.w, self.bounds.h, s[1]
        return x + s[4] * away(x, s[2], w, R) * mirrored(y, s[3], h, R, 1), y + s[4] * away(y, s[3], h, R) * mirrored(x, s[2], w, R, 1)
    end
    local a, b = x, y
    for i = 2, #s, 4 do
        if s[i + 2] ~= 0 then a = a + s[i + 2] * self:_k(x, y, s[i], s[i + 1], s[1], true) end
        if s[i + 3] ~= 0 then b = b + s[i + 3] * self:_k(x, y, s[i], s[i + 1], s[1], false) end
    end
    return a, b
end

function Space:toScreen(u, v)
    local o = self.bounds
    local x, y = u - o.x, v - o.y
    for i = 1, #self.steps do x, y = self:_go(self.steps[i], x, y) end
    return o.x + x, o.y + y
end

--- off: how far from the exact place is near enough, in pixels (for whole pictures); nearly nothing without it.
function Space:toSource(x, y, off)
    local o = self.bounds
    off = off and off * off or 1e-18
    x, y = x - o.x, y - o.y
    for i = #self.steps, 1, -1 do
        local X, Y, s = x, y, self.steps[i]
        local xx, xy, yx, yy, det -- how it stretches there, taken once: a step is small
        for _ = 1, 60 do
            local a, b = self:_go(s, x, y)
            if not det then
                local h = 1e-3
                local a1, b1 = self:_go(s, x + h, y)
                local a2, b2 = self:_go(s, x, y + h)
                xx, yx, xy, yy = (a1 - a) / h, (b1 - b) / h, (a2 - a) / h, (b2 - b) / h
                det = xx * yy - xy * yx
            end
            local da, db = a - X, b - Y
            x, y = x - (yy * da - xy * db) / det, y - (xx * db - yx * da) / det
            if (a - X) ^ 2 + (b - Y) ^ 2 < off then break end
        end
    end
    return o.x + x, o.y + y
end

--- Pulls the places held, from = { { x, y } [, { x, y }] }, to the places `to`, with reach R. Returns the new steps, already added:
-- places that are kept on the screen need only these: map:move(new, x, y). To undo a pull, take its steps off the end again.
function Space:pull(from, to, R)
    local o, new, now, goal = self.bounds, {}, {}, {}
    local function inside(p) return { math.max(1, math.min(o.w - 1, p[1] - o.x)), math.max(1, math.min(o.h - 1, p[2] - o.y)) } end
    for i = 1, #from do now[i], goal[i] = inside(from[i]), inside(to[i]) end
    local function solve(c, along) -- strengths so that every finger keeps its place exactly
        local A, B = now[1], now[2]
        local a, d = self:_k(A[1], A[2], A[1], A[2], R, along), goal[1][c] - A[c]
        if not B then return { d / a }, { a } end
        local e, f = self:_k(B[1], B[2], B[1], B[2], R, along), goal[2][c] - B[c]
        local b, g = self:_k(A[1], A[2], B[1], B[2], R, along), self:_k(B[1], B[2], A[1], A[2], R, along)
        local det = a * e - b * g
        if det < 1e-6 * a * e then return { d / a / 2, f / e / 2 }, { a, e } end
        return { (d * e - b * f) / det, (a * f - g * d) / det }, { a, e }
    end
    for _ = 1, 400 do
        local ax, kx = solve(1, true)
        local ay, ky = solve(2, false)
        local part, most, s = 1, R / 6 / #now, { R } -- so small that the step can be undone
        for i, p in ipairs(now) do
            part = math.min(part, math.min(most, math.min(p[1], o.w - p[1]) / 4) / math.max(1e-9, math.abs(ax[i] * kx[i])),
                math.min(most, math.min(p[2], o.h - p[2]) / 4) / math.max(1e-9, math.abs(ay[i] * ky[i])))
        end
        for i, p in ipairs(now) do
            s[#s + 1] = p[1] s[#s + 1] = p[2] s[#s + 1] = part * ax[i] s[#s + 1] = part * ay[i]
        end
        new[#new + 1], self.steps[#self.steps + 1] = s, s
        for i, p in ipairs(now) do now[i] = { self:_go(s, p[1], p[2]) } end
        if part == 1 then break end
    end
    return new
end

--- The lens of two fingers that go from { { x, y }, { x, y } } to `to`: its centre is the middle between them and goes with it, its width their
-- distance, its dioptre how far they open (a magnifying glass) or close (the opposite): what lies in the middle gets as much larger as their
-- distance. Returns the new steps, as pull does. (masih, 2026-12-31, 13:07)
function Space:lens(from, to)
    local o = self.bounds
    local function middle(p) return { (p[1][1] + p[2][1]) / 2, (p[1][2] + p[2][2]) / 2 } end
    local function half(p) return math.max(1, math.sqrt((p[1][1] - p[2][1]) ^ 2 + (p[1][2] - p[2][2]) ^ 2) / 2) end
    local c, r = middle(to), half(from)
    local goal, new, h = half(to) / r, self:pull({ middle(from) }, { c }, r), 0.5
    c = { c[1] - o.x, c[2] - o.y }
    -- three places in the middle tell how much larger it is by now; the edges of the screen, which stay, work against the lens and push its middle
    local T = { { c[1], c[2] }, { c[1] + h, c[2] }, { c[1], c[2] + h } }
    local function put(s) for i, t in ipairs(T) do T[i] = { self:_go(s, t[1], t[2]) } end end
    -- no range: it ends where the screen does. The edges stay, so what is enlarged takes its room from the rest; when it fills the screen in
    -- one direction a step gives nearly nothing there any more; going on would only pull it long. The other way it ends at one pixel.
    local bx, by, last
    while true do
        local zx, zy = math.max(1e-6, T[2][1] - T[1][1]) / h, math.max(1e-6, T[3][2] - T[1][2]) / h
        local z = math.sqrt(zx * zy)
        local a = math.max(-0.2, math.min(0.2, goal / z - 1)) -- so small that the step can be undone
        if math.abs(a) < 1e-3 or last and math.min(math.abs(zx / bx - 1), math.abs(zy / by - 1)) < 0.2 * math.abs(last) then break end
        bx, by, last = zx, zy, a
        local s = { r * z, c[1], c[2], a }
        new[#new + 1], self.steps[#self.steps + 1] = s, s
        put(s)
        for _i, t in ipairs(self:pull({ { o.x + T[1][1], o.y + T[1][2] } }, { { o.x + c[1], o.y + c[2] } }, r * z)) do new[#new + 1] = t put(t) end
    end
    return new
end

--- How much larger lenses among these steps make a small thing at x, y, the smaller one of along and across. Things are at most of normal size,
-- times this where it is more than 1.
function Space:enlarged(steps, x, y)
    local o, m = self.bounds, 1
    x, y = x - o.x, y - o.y
    for i = 1, #steps do
        local s = steps[i]
        if #s == 4 then
            local z = ((x - s[2]) ^ 2 + (y - s[3]) ^ 2) / s[1] ^ 2
            local g = s[4] * math.exp(-z / 2)
            m = m * math.min(1 + g, 1 + g * (1 - z))
        end
        x, y = self:_go(s, x, y)
    end
    return m
end

function Space:move(steps, x, y)
    local o = self.bounds
    x, y = x - o.x, y - o.y
    for i = 1, #steps do x, y = self:_go(steps[i], x, y) end
    return o.x + x, o.y + y
end

-- The endless plane: endless in width and in height, all of it on the screen, and in each direction zero = infinity: who goes on to infinity
-- comes back to zero, as on a circle (masih, 2026-12-31, 11:28 and 11:29). Two circles make a flat torus, no sphere. One direction, with W the
-- screen, c the hand's place, t the way from it, P the length after which the world returns (nil or 0: endless):
--     cot(pi x / W) = cot(pi c / W) - g(t) / K     K = W sin^2(pi c / W) / pi     g(t) = t, or P / pi tan(pi t / P)
-- dx/dt = 1 at c. Endless: 1 / (1 + (pi t / W)^2) with c in the middle, and the whole endless line is exactly W long. It is a projective map
-- of the circle, so every derivative exists at infinity too (a logistic squeeze breaks there: slopes e^a and e^-a on the two sides).
-- ox, oy = where in the plane we are; the two controls change nothing else.
local Plane = {}
Plane.__index = Plane

function Manifold.plane(screen, cx, cy, ox, oy, px, py)
    return setmetatable({ kind = "plane", bounds = screen, cx = (cx or screen.x + screen.w / 2) - screen.x, cy = (cy or screen.y + screen.h / 2) - screen.y,
        ox = ox or 0, oy = oy or 0, px = px ~= 0 and px, py = py ~= 0 and py }, Plane)
end

-- cos and sin instead of cot and tan: nothing is divided by 0, not even at infinity
local function squeeze(t, c, W, P)
    local a, s, co = math.pi * c / W, t, 1
    if P then s, co = P / math.pi * math.sin(math.pi * t / P), math.cos(math.pi * t / P) end
    local sa = math.sin(a)
    local x = math.atan2(co * sa, co * math.cos(a) - s * math.pi / (W * sa)) * W / math.pi
    return x < 0 and x + W or x
end
local function unsqueeze(x, c, W, P)
    local a, b = math.pi * c / W, math.pi * x / W
    local s, co = W * math.sin(a) * math.sin(b - a) / math.pi, math.sin(b)
    if P then return P / math.pi * math.atan(s * math.pi / (P * co)) end
    return s / co
end

function Plane:toScreen(u, v)
    local o = self.bounds
    return o.x + squeeze(u - self.ox, self.cx, o.w, self.px), o.y + squeeze(v - self.oy, self.cy, o.h, self.py)
end

function Plane:toSource(x, y)
    local o = self.bounds
    x, y = x - o.x, y - o.y
    if x <= 0 or y <= 0 or x >= o.w or y >= o.h then return nil end
    return self.ox + unsqueeze(x, self.cx, o.w, self.px), self.oy + unsqueeze(y, self.cy, o.h, self.py)
end

--- Rolls it so that the source place u, v lies under the finger at x, y (nil: that direction stays). With px, py it returns after one round.
function Plane:hold(u, v, x, y)
    local o = self.bounds
    if x then self.ox = u - unsqueeze(math.max(1, math.min(o.w - 1, x - o.x)), self.cx, o.w, self.px) end
    if y then self.oy = v - unsqueeze(math.max(1, math.min(o.h - 1, y - o.y)), self.cy, o.h, self.py) end
end

--- Two maps one after the other: first a (as the endless plane), then b (as pinned things, Manifold.soft).
function Manifold.chain(a, b)
    local function toSource(_, x, y)
        local u, v = b:toSource(x, y)
        if u then return a:toSource(u, v) end
    end
    local function toScreen(_, u, v)
        local x, y = a:toScreen(u, v)
        if x then return b:toScreen(x, y) end
    end
    return { kind = "chain", bounds = b.bounds, toSource = toSource, toScreen = toScreen,
        contains = function(_, x, y) return not b.contains or b:contains(x, y) end }
end

-- One source with a soft core: far away as Manifold.source, but no direction is missing and the middle is smooth as well.
local Core = {}
Core.__index = Core

function Manifold.core(cx, cy, R, m, core)
    assert(m > 0 and m <= 1 and R > 0 and core > 0)
    return setmetatable({ kind = "core", cx = cx, cy = cy, m = m, core = core, N = (R / core) ^ (1 - m) }, Core)
end

function Core:_f(r) return self.N * (1 + (r / self.core) ^ 2) ^ ((self.m - 1) / 2) end

function Core:toSource(x, y)
    local dx, dy = x - self.cx, y - self.cy
    local f = self:_f(math.sqrt(dx * dx + dy * dy))
    return self.cx + dx * f, self.cy + dy * f
end

function Core:toScreen(u, v)
    local du, dv = u - self.cx, v - self.cy
    local b = math.sqrt(du * du + dv * dv)
    if b == 0 then return u, v end
    local lo, hi = 0, b / self.N
    while hi * self:_f(hi) < b do lo, hi = hi, 2 * hi end
    local r = hi
    for _ = 1, 100 do
        local f, q = self:_f(r), (r / self.core) ^ 2
        local off = f * r - b
        if math.abs(off) < 1e-12 * (1 + b) then break end
        if off < 0 then lo = r else hi = r end
        r = r - off / (f * (1 + self.m * q) / (1 + q))
        if r <= lo or r >= hi then r = (lo + hi) / 2 end
    end
    return self.cx + du * r / b, self.cy + dv * r / b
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

--- How much smaller or larger an icon has to be at u, v: its quantum there against the normal one (masih, 2026-12-31, 11:25: icons are never
-- deformed, but their size follows the grid around their point). `size` is what the icon takes in the source. The smallest stretch of that
-- cell, over four directions, so the icon stays inside it; never more than 1, the size on a flat page.
function Manifold.scale(map, u, v, size)
    if not map then return 1 end
    local least, r, d = 1, size / 2, size / 2 * math.sqrt(0.5)
    for _i, p in ipairs{ { r, 0 }, { d, d }, { 0, r }, { -d, d } } do
        local x1, y1 = map:toScreen(u - p[1], v - p[2])
        local x2, y2 = map:toScreen(u + p[1], v + p[2])
        if x1 and x2 then least = math.min(least, math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / size) end
    end
    return least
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
