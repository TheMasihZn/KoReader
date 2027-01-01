-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The area that a thumb reaches, as the user drew it: one closed line, smoothed (apps/kos/thumbinput.lua).

Pure Lua. A shape is a list of points { {x, y}, ... } in screen pixels; the last point joins the first.

    ThumbShape.smooth(points)             the drawn line as an even, round one
    ThumbShape.contains(shape, x, y)
    ThumbShape.bounds(shape)              { x, y, w, h }
    ThumbShape.spans(shape, y)            { {x1, x2}, ... }: what a horizontal line has inside
    ThumbShape.toScreen(shape, from, to)  the same shape on another screen, at the same corner, never outside it
    ThumbShape.into(shape, rect)          the shape as large as fits into rect, in its own proportions
    ThumbShape.ring(shape, sizes, room, gap, avoid)   places for functions around it, like the bezel of a watch
Tested by tests/kos/thumbinputtest.lua. In words: functions/thumbInput.function.
]]

local ThumbShape = { N = 96 }

local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt

--- `n` points at even distances along the closed line through `points`.
function ThumbShape.even(points, n)
    local length, m = 0, #points
    for i = 1, m do
        local a, b = points[i], points[i % m + 1]
        length = length + sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
    end
    local out = {}
    if m == 0 or length == 0 then return out end
    local step, at, i = length / n, 0, 1
    for k = 0, n - 1 do
        local want = k * step
        while true do
            local a, b = points[i], points[i % m + 1]
            local d = sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
            if at + d >= want or i == m then
                local t = d > 0 and min(1, (want - at) / d) or 0
                out[#out + 1] = { a[1] + t * (b[1] - a[1]), a[2] + t * (b[2] - a[2]) }
                break
            end
            at, i = at + d, i + 1
        end
    end
    return out
end

--- The drawn line, evenly spaced and rounded: every point becomes the weighted mean of its neighbours.
function ThumbShape.smooth(points)
    local p = ThumbShape.even(points, ThumbShape.N)
    local n = #p
    if n == 0 then return p end
    local weights, sum = {}, 0
    for k = -7, 7 do weights[k] = math.exp(-k * k / 18) sum = sum + weights[k] end
    local out = {}
    for i = 1, n do
        local x, y = 0, 0
        for k = -7, 7 do
            local q = p[(i + k - 1) % n + 1]
            x, y = x + weights[k] * q[1], y + weights[k] * q[2]
        end
        out[i] = { floor(x / sum * 10 + 0.5) / 10, floor(y / sum * 10 + 0.5) / 10 }
    end
    return out
end

--- The place that a thumb covers which turned once: everything between its arc and the joint it turned on, as far as that is on the screen.
-- nil when the line is no arc: a line around a place ends where it began.
function ThumbShape.swept(points, w, h)
    local first, last, long = points[1], points[#points], 0
    for i = 2, #points do long = long + math.sqrt((points[i][1] - points[i - 1][1]) ^ 2 + (points[i][2] - points[i - 1][2]) ^ 2) end
    if #points < 5 or (first[1] - last[1]) ^ 2 + (first[2] - last[2]) ^ 2 < (long / 2) ^ 2 then return nil end
    local arc = require("apps/kos/ui/manifold").arc(points)
    if not arc or arc.r > math.max(w, h) then return nil end
    for _i, p in ipairs(points) do
        if math.abs(math.sqrt((p[1] - arc.cx) ^ 2 + (p[2] - arc.cy) ^ 2) - arc.r) > arc.r / 8 then return nil end
    end
    local out = {}
    for i = 0, 24 do
        local t = arc.from + (arc.to - arc.from) * i / 24
        out[#out + 1] = { arc.cx + arc.r * math.cos(t), arc.cy + arc.r * math.sin(t) }
    end
    for i = 24, 0, -1 do out[#out + 1] = { arc.cx + (out[i + 1][1] - arc.cx) / 24, arc.cy + (out[i + 1][2] - arc.cy) / 24 } end -- round the joint
    for _i, p in ipairs(out) do p[1], p[2] = math.max(0, math.min(w - 1, p[1])), math.max(0, math.min(h - 1, p[2])) end
    return out
end

function ThumbShape.bounds(shape)
    local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(shape) do
        x1, y1, x2, y2 = min(x1, p[1]), min(y1, p[2]), max(x2, p[1]), max(y2, p[2])
    end
    if x2 < x1 then return { x = 0, y = 0, w = 0, h = 0 } end
    return { x = floor(x1), y = floor(y1), w = math.ceil(x2) - floor(x1), h = math.ceil(y2) - floor(y1) }
end

-- Where the line crosses the height y: { {x, +1 or -1}, ... } from left to right.
local function crossings(shape, y)
    local out, n = {}, #shape
    for i = 1, n do
        local a, b = shape[i], shape[i % n + 1]
        if (a[2] <= y) ~= (b[2] <= y) then
            out[#out + 1] = { a[1] + (y - a[2]) / (b[2] - a[2]) * (b[1] - a[1]), b[2] > a[2] and 1 or -1 }
        end
    end
    table.sort(out, function(p, q) return p[1] < q[1] end)
    return out
end

--- Parts drawn twice (the end over the beginning) stay inside: what the line goes around counts, not how often.
function ThumbShape.spans(shape, y)
    local out, wind, from = {}, 0, nil
    for _, c in ipairs(crossings(shape, y)) do
        local before = wind
        wind = wind + c[2]
        if before == 0 then from = c[1]
        elseif wind == 0 and c[1] > from then out[#out + 1] = { from, c[1] } end
    end
    return out
end

function ThumbShape.contains(shape, x, y)
    for _, s in ipairs(ThumbShape.spans(shape, y)) do
        if x >= s[1] and x <= s[2] then return true end
    end
    return false
end

local function moved(shape, k, dx, dy)
    local out = {}
    for i, p in ipairs(shape) do out[i] = { p[1] * k + dx, p[2] * k + dy } end
    return out
end

--- from, to: { w, h }. A thumb doesn't grow with the screen: the size stays, unless the screen is too small for it.
function ThumbShape.toScreen(shape, from, to)
    local b = ThumbShape.bounds(shape)
    local k = min(1, to.w / max(1, b.w), to.h / max(1, b.h))
    local w, h = b.w * k, b.h * k
    local right = b.x + b.w / 2 > from.w / 2
    local low = b.y + b.h / 2 > from.h / 2
    local x = right and to.w - (from.w - b.x - b.w) - w or b.x
    local y = low and to.h - (from.h - b.y - b.h) - h or b.y
    x, y = max(0, min(to.w - w, x)), max(0, min(to.h - h, y))
    return moved(shape, k, x - b.x * k, y - b.y * k)
end

function ThumbShape.into(shape, rect)
    local b = ThumbShape.bounds(shape)
    local k = min(rect.w / max(1, b.w), rect.h / max(1, b.h))
    return moved(shape, k, rect.x + (rect.w - b.w * k) / 2 - b.x * k, rect.y + (rect.h - b.h * k) / 2 - b.y * k)
end

local function meet(a, b, gap)
    return a.x < b.x + b.w + gap and b.x < a.x + a.w + gap and a.y < b.y + b.h + gap and b.y < a.y + a.h + gap
end

-- Does the rectangle, `gap` larger on each side, touch the shape?
local function touches(shape, points, r, gap)
    local x1, y1, x2, y2 = r.x - gap, r.y - gap, r.x + r.w + gap, r.y + r.h + gap
    for _, p in ipairs(points) do
        if p[1] > x1 and p[1] < x2 and p[2] > y1 and p[2] < y2 then return true end
    end
    return ThumbShape.contains(shape, r.x + r.w / 2, r.y + r.h / 2)
end

--- Places around the shape, clockwise, for boxes of `sizes` { {w, h}, ... }, all inside `room` and clear of each other
-- and of `avoid` (more rectangles). They start where the ring comes back onto the screen, or at the top when all of it
-- is on the screen. Fewer places than sizes: the rest has no room.
function ThumbShape.ring(shape, sizes, room, gap, avoid)
    local n = 240
    local points = ThumbShape.even(shape, n)
    if #points < n then return {} end
    local area = 0
    for i = 1, n do
        local a, b = points[i], points[i % n + 1]
        area = area + a[1] * b[2] - b[1] * a[2]
    end
    if area < 0 then -- clockwise on a screen, where y grows downwards, is a positive area
        local r = {}
        for i = n, 1, -1 do r[#r + 1] = points[i] end
        points = r
    end
    local function normal(i)
        local a, b = points[(i - 5) % n + 1], points[(i + 3) % n + 1]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local d = max(1e-6, sqrt(dx * dx + dy * dy))
        return dy / d, -dx / d
    end
    local function fits(r)
        return r.x >= room.x and r.y >= room.y and r.x + r.w <= room.x + room.w and r.y + r.h <= room.y + room.h
    end
    -- The box beside point i, as near as it can be.
    local function beside(i, size)
        local nx, ny = normal(i)
        local d = abs(nx) * size[1] / 2 + abs(ny) * size[2] / 2 + gap
        for _ = 1, 12 do
            local r = { x = floor(points[i][1] + nx * d - size[1] / 2), y = floor(points[i][2] + ny * d - size[2] / 2),
                w = size[1], h = size[2] }
            if not fits(r) then return nil end
            if not touches(shape, points, r, gap / 2) then return r end
            d = d + gap
        end
    end
    local start, longest, run = nil, 0, 0
    for i = 1, 2 * n do
        local k = (i - 1) % n + 1
        if sizes[1] and beside(k, sizes[1]) then run = 0 else
            run = run + 1
            if run > longest and run <= n then longest, start = run, k % n + 1 end
        end
    end
    if not start then
        start = 1
        for i = 2, n do if points[i][2] < points[start][2] then start = i end end
    end
    local out, i = {}, 0
    for _, size in ipairs(sizes) do
        local place
        while i < n and not place do
            local r = beside((start + i - 1) % n + 1, size)
            i = i + 1
            if r then
                place = r
                for _, o in ipairs(out) do if meet(r, o, gap) then place = nil break end end
                for _, o in ipairs(avoid or {}) do if place and meet(r, o, gap) then place = nil end end
            end
        end
        if not place then break end
        out[#out + 1] = place
    end
    return out
end

return ThumbShape
