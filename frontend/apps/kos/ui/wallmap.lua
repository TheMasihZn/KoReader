-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The endless table: a wall that is closed in both directions, seen by one who stands still (masih, 2026-12-31: like a table whose cloth two people
pull, so that other sheets come in front of you). Whoever goes on for ever comes back to where they began.

One direction (the other works in the same way, on its own). s = length on the wall from the place straight ahead, -S .. S; S and -S are one place.
masih, 2026-12-31: the plane is flat, only a narrow band at the edge is squeezed. F = W / 2 - band is where it begins:

    dx/ds = 1                                  |s| <= F            full size, not one pixel is moved
            1 - (1 - m) h((|s| - F) / band)    F .. W / 2          h(u) = u^4 (35 - 84 u + 70 u^2 - 20 u^3)
            m = band / (2 S - W + band)        W / 2 .. S          all the rest of the round, evenly; so x(S) = W / 2

Never above 1, never below m > 0: nothing is hidden and each touch has one way back. x has four continuous derivatives, also where the ends join.

    WallMap.lens(S, W, band)             { x(s), s(x), slope(s) }
    WallMap.wide(S, W, near)             the same for the overview (masih, 2026-12-31 17:16: the version before this one): everything is smaller the
                                         further away it is, r = s / (1 - (s / S)^8), x = m s + (1 - m) r / (1 + |r / a|^p)^(1/p)
    WallMap.near(wall, s, t)             1 where a sheet stands straight ahead, 0 far from every one: there the overview is flatter
    WallMap.zoom(goal, W, H, band)       two fingers: first the band gets narrower, down to a pixel or two, and the flat middle wider; what is
                                         left of the zoom after that is for the lens: band, rest
    WallMap.wrap(t, n)                   t as the shortest way round n
    WallMap.wall(o)                      what stands where: o = { count, cw, ch, W, H, sheets = { { id, c, r, w, h }, … }, hide, rows, cols, need, square }:
                                         sheets on whole cells of cw x ch, their upper left one at column c, row r, or the nearest place that
                                         is free; the `count` icons in the cells that are left; hide[i]: that one is open as a sheet
        wall.S, T, cols, rows, sheets    each sheet with s, t: its middle
        wall:place(i), wall:at(s, t)     the middle of a cell; what stands at a place: { sheet, dx, dy } from its middle, or { i }, or {}
    WallMap.view(wall, s, t, W, H, bend, band, top) band = "wide": the overview; top = rows of the screen above it. to(ds, dt) -> x, y;  from(x, y) -> ds, dt;  scale(ds, dt, size): how large an icon is there, at most 1, or
                                         what a lens makes of it
    WallMap.bend(shapes, W, H, quick)    what is pinned stays, all else bends around it (Manifold.soft): toSource(x, y), forward(u, v)
    WallMap.magnify(x, y, r, goal, W, H, under)   the lens of two fingers, before the bend of the pins: the same, and gain(u, v)

Pure. Test: luajit tools/corridor/wallmap_test.lua. Function: endlessWall.
]]

local WallMap = {}
local floor, ceil, abs, min, max = math.floor, math.ceil, math.abs, math.min, math.max

function WallMap.wrap(t, n) return t - n * floor(t / n + 0.5) end
local wrap = WallMap.wrap

function WallMap.lens(S, W, band)
    local F = W / 2 - band
    local m = band / (2 * S - W + band)
    local L = { S = S, W = W, m = m, F = F }
    local function x(s)
        local k = floor(s / 2 / S + 0.5)
        s = s - 2 * S * k
        local z = abs(s)
        if z > F then
            local u = min(1, (z - F) / band)
            z = z - (1 - m) * (band * u ^ 5 * (7 - 14 * u + 10 * u * u - 2.5 * u ^ 3) + max(0, z - W / 2))
        end
        return k * W + (s < 0 and -z or z)
    end
    local function slope(s)
        local u = (abs(wrap(s, 2 * S)) - F) / band
        if u <= 0 then return 1 elseif u >= 1 then return m end
        return 1 - (1 - m) * u ^ 4 * (35 - 84 * u + 70 * u * u - 20 * u ^ 3)
    end
    L.x, L.slope = x, slope
    local mid = x(W / 2)
    function L.s(X)
        local k = floor(X / W + 0.5)
        X = X - k * W
        local z = abs(X)
        local t = z
        if z >= mid then t = min(S, W / 2 + (z - mid) / m)
        elseif z > F then -- Newton between two places on both sides of the answer
            local lo, hi = F, W / 2
            for _ = 1, 60 do
                local o = x(t) - z
                if abs(o) < 1e-9 then break end
                if o < 0 then lo = t else hi = t end
                t = t - o / slope(t)
                if t <= lo or t >= hi then t = (lo + hi) / 2 end
            end
        end
        return 2 * S * k + (X < 0 and -t or t)
    end
    return L
end

function WallMap.near(wall, s, t)
    local r = 1
    for _i, p in ipairs(wall.sheets) do
        r = r * (1 - 1 / (1 + (wrap(p.s - s, wall.S) / (0.62 * p.w)) ^ 8 + (wrap(p.t - t, wall.T) / (0.62 * p.h)) ^ 8))
    end
    return 1 - r
end

function WallMap.wide(S, W, f)
    local edge, p = 0.42 - 0.27 * f, 4 + 6 * f
    local m = edge * W / 2 / S
    local a = (1 - edge) * W / 2 / (1 - m)
    local L = { S = S, W = W, m = m, a = a }
    local function x(s)
        local k = floor(s / 2 / S + 0.5)
        s = s - 2 * S * k
        local z = s / S
        z = z * z z = z * z z = z * z
        local r = z < 1 and abs(s) / (1 - z) / a or math.huge
        local way = r > 1 and (1 + r ^ -p) ^ (-1 / p) or r * (1 + r ^ p) ^ (-1 / p)
        return k * W + m * s + (1 - m) * a * (s < 0 and -way or way)
    end
    local function slope(s)
        s = wrap(s, 2 * S)
        local z = s / S
        z = z * z z = z * z z = z * z
        local e = 1 - z
        if e < 1e-9 then return m end
        return m + (1 - m) * (1 + (abs(s) / e / a) ^ p) ^ (-1 / p - 1) * (1 + 7 * z) / e / e
    end
    L.x, L.slope = x, slope
    function L.s(X) -- Newton between two places on both sides of the answer
        local k = floor(X / W + 0.5)
        X = X - k * W
        local z, lo, hi = abs(X), 0, S
        local t = min(z, S)
        for _ = 1, 80 do
            local o = x(min(t, S * (1 - 1e-15))) - z
            if abs(o) < 1e-9 then break end
            if o < 0 then lo = t else hi = t end
            t = t - o / slope(t)
            if t <= lo or t >= hi then t = (lo + hi) / 2 end
        end
        return 2 * S * k + (X < 0 and -t or t)
    end
    return L
end

function WallMap.zoom(goal, W, H, band)
    local long, least = min(W, H) / 2, min(2, band)
    local first = max(1, min(goal, (long - least) / (long - band)))
    return long - first * (long - band), goal / first
end

local Wall = {}
Wall.__index = Wall

-- masih, 2026-12-31: a program opens in the place of its icon, the icons around it move aside without being deformed, and when it closes no
-- hole stays. The law is that of functions/fermionTable.function: one thing in a cell. Each icon has a first place that it never loses (columns
-- from the lower end up, in their order). Only the rows that a sheet covers move, to both sides of it, by whole cells and no further than they
-- must; so when it closes everything is back. The table has no end: where a row is full it gets more columns.

--- One row: `icons` = { { i, u }, … } in their order, `cells` = the free places in theirs. Which cell for which icon: the shortest ways together.
local function row(icons, cells)
    local K, F, before, from = #icons, #cells, {}, {}
    for f = 0, F do before[f] = 0 end
    for k = 1, K do
        local now, took = { [0] = math.huge }, {}
        for f = 1, F do
            local here = before[f - 1] + abs(icons[k][2] - cells[f])
            if f >= k and here < now[f - 1] then now[f], took[f] = here, true else now[f] = now[f - 1] end
        end
        before, from[k] = now, took
    end
    local out, f = {}, F
    for k = K, 1, -1 do
        while not from[k][f] do f = f - 1 end
        out[k], f = cells[f], f - 1
    end
    return out
end

function WallMap.wall(o)
    local cw, ch, W, H, hide = o.cw, o.ch, o.W, o.H, o.hide or {}
    local tall, wide, count = 0, 0, o.count
    for _i, p in ipairs(o.sheets) do
        p.n, p.m = ceil(p.w / cw), ceil(p.h / ch)
        tall, wide = max(tall, p.m), max(wide, p.n)
    end
    tall = max(tall, o.need or 0)
    -- masih, 2026-12-31: everything square and symmetric: as many columns as rows, at most one more
    local over = o.square and 1.02 or 1.1 -- a round is a little more than the page
    local rows = max(ceil(over * H / ch), tall + 1, o.square and floor(math.sqrt(count) + 0.5) or floor(math.sqrt(count * cw * H / ch / W)), 1)
    -- a wall that was once laid out keeps its height as long as it fits: what stands on it stays where it is
    if o.rows and o.rows >= rows then rows = o.rows end
    local cols = max(ceil(count / rows), ceil(over * W / cw), wide + 1, o.cols or 0)
    local wall, taken
    local function free(c, r, p)
        for i = 0, p.n - 1 do for j = 0, p.m - 1 do if taken[(c + i) % cols * rows + (r + j) % rows] then return false end end end
        return true
    end
    while not wall do
        wall, taken = setmetatable({ cw = cw, ch = ch, count = o.count, rows = rows, cols = cols, S = cols * cw, T = rows * ch, seg = {}, sheets = {}, cell = {}, icon = {} }, Wall), {}
        local order, place = {}, {}
        for _i, p in ipairs(o.sheets) do if p.first then order[1] = p end end -- the one in the hand; the others give way
        for _i, p in ipairs(o.sheets) do if not p.first then order[#order + 1] = p end end
        for _i, p in ipairs(order) do -- where it wants to be, else the nearest free place
            local best, c0, r0
            for c = 0, cols - 1 do for r = 0, rows - 1 do
                local far = (wrap(c - p.c, cols) * cw) ^ 2 + (wrap(r - p.r, rows) * ch) ^ 2
                if (not best or far < best) and free(c, r, p) then best, c0, r0 = far, c, r end
            end end
            if not best then wall = nil break end
            for i = 0, p.n - 1 do for j = 0, p.m - 1 do taken[(c0 + i) % cols * rows + (r0 + j) % rows] = true end end
            place[p] = { id = p.id, c = c0, r = r0, s = floor((c0 + p.n / 2) * cw) % wall.S, t = floor((r0 + p.m / 2) * ch) % wall.T, w = p.w, h = p.h }
        end
        for _i, p in ipairs(wall and o.sheets or {}) do wall.sheets[#wall.sheets + 1] = place[p] end
        for r = 0, rows - 1 do -- room for a whole row beside what covers it
            local full = 0
            for c = 0, cols - 1 do if taken[c * rows + r] then full = full + 1 end end
            if wall and full > 0 then
                for i = rows - r, count, rows do if not hide[i] then full = full + 1 end end
                if full > cols then wall = nil end
            end
        end
        if not wall then cols = cols + 1 end
    end
    for c = 0, cols - 1 do wall.seg[c + 1] = { col = c, s = c * cw, w = cw } end
    for r = 0, rows - 1 do
        local m, icons, cells = nil, {}, {}
        local function along(c) return m and (c - m) % cols or c end -- from the middle of what covers it to the right, all the way round to its left side
        for _i, p in ipairs(wall.sheets) do if (r - p.r) % rows < ceil(p.h / ch) then m = p.c + (ceil(p.w / cw) - 1) / 2 end end
        for i = rows - r, count, rows do if not hide[i] then
            local c = floor((i - 1) / rows)
            icons[#icons + 1] = { i, along(c) }
        end end
        for c = 0, cols - 1 do if not taken[c * rows + r] then cells[#cells + 1] = along(c) end end
        if m then
            table.sort(icons, function(a, b) return a[2] < b[2] end)
            table.sort(cells)
        end
        for k, u in ipairs(row(icons, cells)) do
            local at = floor((u + (m or 0)) % cols + 0.5) % cols * rows + r
            wall.cell[icons[k][1]], wall.icon[at] = at, icons[k][1]
        end
    end
    return wall
end

function Wall:place(i) -- i from 1; nil for one that is open as a sheet
    local k = self.cell[i]
    if k then return (floor(k / self.rows) + 0.5) * self.cw, (k % self.rows + 0.5) * self.ch end
end

function Wall:segment(s)
    s = s % self.S
    for _i, g in ipairs(self.seg) do if s < g.s + g.w then return g end end
    return self.seg[1]
end

function Wall:at(s, t)
    for i = #self.sheets, 1, -1 do
        local p = self.sheets[i]
        local dx, dy = wrap(s - p.s, self.S), wrap(t - p.t, self.T)
        if abs(dx) <= p.w / 2 and abs(dy) <= p.h / 2 then return { sheet = p, dx = dx, dy = dy } end
    end
    local i = self.icon[min(self.cols - 1, floor(s % self.S / self.cw)) * self.rows + min(self.rows - 1, floor(t % self.T / self.ch))]
    return i and { i = i } or {}
end

function WallMap.view(wall, s, t, W, H, bend, band, top, near) -- near: optional, as if one stood so near to a program
    band, top = band or wall.cw / 4, top or 0 -- half a quantum: a cell is two wide
    local lens = band == "wide" and WallMap.wide or WallMap.lens
    if band == "wide" then band = near or WallMap.near(wall, s, t) end
    local X, Y = lens(wall.S / 2, W, band), lens(wall.T / 2, H - top, band)
    local cx, cy = floor(W / 2), top + floor((H - top) / 2)
    local V = { X = X, Y = Y, cx = cx, cy = cy }
    function V.to(ds, dt)
        local u, v = cx + X.x(ds), cy + Y.x(dt)
        if bend then return bend.forward(u, v) end
        return u, v
    end
    function V.from(x, y)
        if bend then x, y = bend.toSource(x, y) end
        return X.s(x - cx), Y.s(y - cy)
    end
    -- masih's rule: icons are not deformed; they are as much smaller as their quantum is squeezed: the smallest stretch in four directions, at most 1
    function V.scale(ds, dt, size)
        local r, k = size / 2, bend and bend.gain and max(1, bend.gain(cx + X.x(ds), cy + Y.x(dt))) or 1 -- larger only under a lens
        local d = r * math.sqrt(0.5)
        for i = 1, 4 do
            local a, b = i == 1 and r or i == 2 and d or i == 3 and 0 or -d, i == 1 and 0 or i == 3 and r or d
            local x0, y0 = V.to(ds - a, dt - b)
            local x1, y1 = V.to(ds + a, dt + b)
            k = min(k, math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2) / size)
        end
        return k
    end
    return V
end

---------------------------------------------------------------- around what is pinned

local STEP = 8 -- pixels between the places at which the way is known; between them it is a straight line

local function first(n) return n > 2 and 0 or 1 end -- X and Y are counted from 0

function WallMap.writeBend(file, key, lists)
    local ffi, f = require("ffi"), io.open(file .. ".new", "wb")
    if not f then return end
    f:write(key, "\n")
    for n, list in ipairs(lists) do
        local from = first(n)
        local d = ffi.new("double[?]", #list - from + 1)
        for i = from, #list do d[i - from] = list[i] end
        f:write(#list - from + 1, "\n", ffi.string(d, ffi.sizeof(d)))
    end
    return f:close() and os.rename(file .. ".new", file)
end

function WallMap.readBend(file, key)
    local f = io.open(file, "rb")
    if not f then return end
    local out = f:read("*l") == key and {} or nil
    for n = 1, out and 4 or 0 do
        local count, from = tonumber(f:read("*l") or ""), first(n)
        local data = count and count > 0 and count < 1e7 and f:read(8 * count)
        if not data or #data < 8 * count then out = nil break end
        local d, list = require("ffi").cast("const double*", data), {}
        for i = 0, count - 1 do list[i + from] = d[i] end
        out[n] = list
    end
    f:close()
    return out
end

--- `file`: a bend that was kept there (B.keep) is read, when it is the one of these shapes: numbers of 8 bytes, so it is the same to the last bit.
function WallMap.bend(shapes, W, H, quick, file)
    local Manifold = require("apps/kos/ui/manifold")
    local mesh = Manifold.MESH
    local key = table.concat({ "bend 1", W, H, tostring(Manifold.STIFF) }, " ") -- another number when the calculation below becomes another one
    for _i, k in ipairs(shapes) do for _j, n in ipairs{ "x", "y", "w", "h", "cx", "cy", "r" } do key = key .. (k[n] and (" %s%.17g"):format(n, k[n]) or "") end end
    local kept = file and not quick and WallMap.readBend(file, key)
    Manifold.MESH = quick and 32 or 80
    local ok, map = true, kept and Manifold.known(shapes, { x = 0, y = 0, w = W, h = H }, kept[1], kept[2])
    if not map then kept = nil ok, map = pcall(Manifold.soft, shapes, { x = 0, y = 0, w = W, h = H }) end
    Manifold.MESH = mesh
    if not ok then error(map, 0) end
    local step = quick and 2 * STEP or STEP

    local function back(u, v, x, y) -- Newton from a place that is near already
        local pu, pv, a, b, c, d = map:_at(x, y)
        local off = (pu - u) ^ 2 + (pv - v) ^ 2
        for _ = 1, 30 do
            if off < 1e-4 then break end
            local det = a * d - b * c
            local dx, dy = (d * (pu - u) - b * (pv - v)) / det, (a * (pv - v) - c * (pu - u)) / det
            local k, better = 1, false
            for _j = 1, 16 do
                local x2, y2 = max(0, min(W, x - k * dx)), max(0, min(H, y - k * dy))
                local u2, v2, a2, b2, c2, d2 = map:_at(x2, y2)
                local off2 = (u2 - u) ^ 2 + (v2 - v) ^ 2
                if off2 < off then x, y, pu, pv, a, b, c, d, off, better = x2, y2, u2, v2, a2, b2, c2, d2, off2, true break end
                k = k / 2
            end
            if not better then break end
        end
        if off > 1 then return map:toScreen(u, v) end
        return x, y
    end

    local nx, ny = ceil(W / step), ceil(H / step)
    local X, Y = {}, {}
    if kept and #kept[3] == (nx + 1) * (ny + 1) - 1 then X, Y = kept[3], kept[4] else kept = nil end
    for j = 0, kept and -1 or ny do
        local x, y = 0, j * H / ny
        for i = 0, nx do
            x, y = back(i * W / nx, j * H / ny, x, y)
            X[j * (nx + 1) + i], Y[j * (nx + 1) + i] = x, y
        end
    end
    local B = { map = map, W = W, H = H, kept = kept and true }
    function B.keep(to) if not quick then return WallMap.writeBend(to, key, { map.u, map.v, X, Y }) end end
    function B.toSource(x, y)
        local u, v = map:_at(max(0, min(W, x)), max(0, min(H, y)))
        return u, v
    end
    function B.forward(u, v)
        if u < 0 or u > W or v < 0 or v > H then return u, v end
        local fx, fy = u / W * nx, v / H * ny
        local i, j = min(nx - 1, floor(fx)), min(ny - 1, floor(fy))
        local a, b = fx - i, fy - j
        local k = j * (nx + 1) + i
        local l = k + nx + 1
        local x = (X[k] * (1 - a) + X[k + 1] * a) * (1 - b) + (X[l] * (1 - a) + X[l + 1] * a) * b
        local y = (Y[k] * (1 - a) + Y[k + 1] * a) * (1 - b) + (Y[l] * (1 - a) + Y[l + 1] * a) * b
        -- beside something pinned one step spreads over many pixels: there the exact way
        local wide = abs(X[k + 1] - X[k]) + abs(Y[l] - Y[k]) + abs(X[l + 1] - X[l]) + abs(Y[l + 1] - Y[k + 1]) + abs(X[l] - X[k]) + abs(Y[k + 1] - Y[k])
        if not quick and wide > 5.5 * step then return back(u, v, x, y) end
        return x, y
    end
    return B
end

---------------------------------------------------------------- the lens of two fingers

--- masih, 2026-12-31: zooming lays a lens on the table; its middle is what lies between the fingers, its length and dioptre come from the gesture.
-- x, y = its middle on the screen, r = how far it reaches, goal = how many times larger the middle shall be (below 1: the opposite lens); no
-- range, B.reached = what the screen has room for. The curve itself is Space:lens (ui/manifold.lua); the edges of the screen stay. `under` = the bend of the pins, which comes after it, or nil.
-- mesh(step) = { [2 k], [2 k + 1] }: the places it comes from, every `step` pixels, for whole pictures.
function WallMap.magnify(x, y, r, goal, W, H, under)
    local space = require("apps/kos/ui/manifold").space({ x = 0, y = 0, w = W, h = H })
    x, y = max(1, min(W - 1, x)), max(1, min(H - 1, y))
    local steps = space:lens({ { x - r, y }, { x + r, y } }, { { x - r * goal, y }, { x + r * goal, y } })
    local h, a, b = 0.25, { x, y }, { x, y }
    a[1], a[2] = space:toScreen(x - h, y - h)
    b[1], b[2] = space:toScreen(x + h, y + h)
    local B = { W = W, H = H, under = under, lens = true, reached = math.sqrt(max(1e-9, (b[1] - a[1]) * (b[2] - a[2]))) / 2 / h }
    function B.gain(u, v) return space:enlarged(steps, u, v) end
    function B.forward(u, v)
        if u < 0 or u > W or v < 0 or v > H then return u, v end
        u, v = space:toScreen(u, v)
        if under then return under.forward(u, v) end
        return u, v
    end
    function B.toSource(a, b)
        a, b = max(0, min(W, a)), max(0, min(H, b))
        if under then a, b = under.toSource(a, b) end
        return space:toSource(a, b)
    end
    function B.mesh(step)
        local nx, ny, t = ceil(W / step), ceil(H / step), {}
        for j = 0, ny do for i = 0, nx do
            local k = 2 * (j * (nx + 1) + i)
            t[k], t[k + 1] = space:toSource(i * step, j * step, 0.02) -- a little beyond the edge the mirror images go on
        end end
        return t, nx, ny
    end
    return B
end

--- The nearest place for r = { x, y, w, h } inside W x H where it lies on none of the others, or nil. It touches the edges of what is in its
-- way, so only those have to be tried.
function WallMap.free(r, others, W, H)
    local xs, ys, bx, by, best = { max(0, min(W - r.w, r.x)), 0, W - r.w }, { max(0, min(H - r.h, r.y)), 0, H - r.h }, nil, nil, 1 / 0
    for _i, o in ipairs(others) do
        xs[#xs + 1], xs[#xs + 2] = o.x - r.w, o.x + o.w
        ys[#ys + 1], ys[#ys + 2] = o.y - r.h, o.y + o.h
    end
    for _i, x in ipairs(xs) do for _j, y in ipairs(ys) do
        local far = (x - r.x) ^ 2 + (y - r.y) ^ 2
        if far < best and x >= 0 and y >= 0 and x + r.w <= W and y + r.h <= H then
            local clear = true
            for _k, o in ipairs(others) do
                if x < o.x + o.w and o.x < x + r.w and y < o.y + o.h and o.y < y + r.h then clear = false break end
            end
            if clear then bx, by, best = x, y, far end
        end
    end end
    return bx, by
end

return WallMap
