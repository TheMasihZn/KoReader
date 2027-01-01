-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Reach keyboard: lays the keys out inside the area a thumb can reach, whatever its shape
(masih 2026-12-23): a rectangle, a circle, or any outline the user drew (a polygon), even one
taller than wide. Keys never get smaller than a pressable size; when there is not room for all
of them, the least important go first (arrows first), and the rest wait behind a "more" key.
Spare room is not wasted: the space bar grows into it, and the caller may offer extra keys
(symbols) that fill it.

    ReachKeys.plan(area, keys, opts) -> { page, pages, size, box = {x, y, w, h} of all squares, keys = { {id, x, y, w, h} }, dropped = {id...} }

area   { kind = "rect", x, y, w, h } | { kind = "circle", cx, cy, r }
       | { kind = "polygon", points = { {x, y}, ... } }   (screen pixels)
       from_right, from_bottom = true: the squares are counted from that side
keys   in the layout's own (optimised) order: { id, group = "essential"|"letter"|"other", rank }
       rank: lower is more important (essential and other keys); letters keep their order.
       beside = the id of an essential key with a lower rank: this one takes the free cell nearest to it
opts   min_px (smallest key side, default 7 mm at 160 dpi), max_px (largest), gap (px between keys),
       count (room for this many keys although fewer are asked for: all pages of a keyboard then have the
       same squares, and a key that is on several pages stays where it is),
       page (1): when not all keys find room, the others are on further pages. The essential keys and "more", the key that
       turns the page, stand in the same places on each, so the finger that went there also comes back; what a further page
       holds lies in the corner of the hand (masih 2027-01-01), in the order of the layout.
       anchor {x, y} (where the thumb rests: the most comfortable spot; default the area's centre)

Placement: the space bar first takes up to 3 cells in a row if there is spare room; then the
most comfortable cells (nearest the anchor) take the essential keys, by rank;
the next cells take the letters, arranged in reading order so neighbours stay neighbours as in
the layout; the farthest take the other keys. Pure: no device code (tools/corridor/reachkeys_test.lua).
]]

local ReachKeys = {
    MIN_MM = 7, -- a key is never smaller than this (a fingertip)
}

local function inPolygon(pts, x, y)
    local inside, j = false, #pts
    for i = 1, #pts do
        local xi, yi, xj, yj = pts[i][1] or pts[i].x, pts[i][2] or pts[i].y, pts[j][1] or pts[j].x, pts[j][2] or pts[j].y
        if ((yi > y) ~= (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi) + xi) then inside = not inside end
        j = i
    end
    return inside
end

--- pure: is the point inside the area?
function ReachKeys.inside(area, x, y)
    if area.kind == "rect" then
        return x >= area.x and x <= area.x + area.w and y >= area.y and y <= area.y + area.h
    elseif area.kind == "circle" then
        return (x - area.cx) ^ 2 + (y - area.cy) ^ 2 <= area.r ^ 2
    elseif area.kind == "polygon" then
        return inPolygon(area.points, x, y)
    end
    return false
end

--- pure: the area's bounding box {x, y, w, h}
function ReachKeys.bounds(area)
    if area.kind == "rect" then return { x = area.x, y = area.y, w = area.w, h = area.h } end
    if area.kind == "circle" then return { x = area.cx - area.r, y = area.cy - area.r, w = 2 * area.r, h = 2 * area.r } end
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(area.points or {}) do
        local px, py = p[1] or p.x, p[2] or p.y
        x0, y0, x1, y1 = math.min(x0, px), math.min(y0, py), math.max(x1, px), math.max(y1, py)
    end
    if x0 > x1 then return { x = 0, y = 0, w = 0, h = 0 } end
    return { x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end

--- pure: a square of side s at (x, y) lies inside the area (corners, edge middles and centre)
local function squareInside(area, x, y, s)
    for _, f in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 }, { 0.5, 0 }, { 0, 0.5 }, { 1, 0.5 }, { 0.5, 1 }, { 0.5, 0.5 } }) do
        if not ReachKeys.inside(area, x + f[1] * s, y + f[2] * s) then return false end
    end
    return true
end

--- pure: the free squares of side s (pitch s + gap) that fit inside the area. Rows may be staggered
-- by half a key, like a honeycomb, when that fits more (curved outlines).
function ReachKeys.cells(area, s, gap)
    gap = gap or 0
    local b = ReachKeys.bounds(area)
    local pitch = s + gap
    local best
    for _, stagger in ipairs({ 0, 0.5 }) do
        local out, row = {}, 0
        local y = b.y
        while y + s <= b.y + b.h + 0.001 do
            local x = b.x + ((row % 2 == 1) and stagger * pitch or 0)
            while x + s <= b.x + b.w + 0.001 do
                -- counted from the corner where the hand is, so that the keys keep `gap` from it and never move
                local cx = area.from_right and 2 * b.x + b.w - x - s or x
                local cy = area.from_bottom and 2 * b.y + b.h - y - s or y
                if squareInside(area, cx - (area.from_right and 0.01 or 0), cy - (area.from_bottom and 0.01 or 0), s) then out[#out + 1] = { x = math.floor(cx + 0.5), y = math.floor(cy + 0.5), row = row } end
                x = x + pitch
            end
            y = y + pitch
            row = row + 1
        end
        if not best or #out > #best then best = out end
    end
    return best
end

local function centre(area)
    if area.kind == "circle" then return { x = area.cx, y = area.cy } end
    if area.kind == "polygon" and #(area.points or {}) > 0 then
        local sx, sy = 0, 0
        for _, p in ipairs(area.points) do sx, sy = sx + (p[1] or p.x), sy + (p[2] or p.y) end
        return { x = sx / #area.points, y = sy / #area.points }
    end
    local b = ReachKeys.bounds(area)
    return { x = b.x + b.w / 2, y = b.y + b.h / 2 }
end

--- pure: smallest key side in px for a dpi (MIN_MM, the size of a fingertip)
function ReachKeys.minPx(dpi)
    return math.ceil(ReachKeys.MIN_MM / 25.4 * ((dpi and dpi > 0) and dpi or 160))
end

--- pure: see the module comment.
function ReachKeys.plan(area, keys, opts)
    opts = opts or {}
    local min_px = math.max(1, opts.min_px or ReachKeys.minPx(160))
    local b = ReachKeys.bounds(area)
    local q = opts.q -- the sides are whole q (apps/kos/ui/quantum.lua)
    if q then min_px = math.ceil(min_px / q) * q end
    local max_px = math.max(min_px, opts.max_px or math.floor(math.min(b.w, b.h)))
    local gap = opts.gap or 0
    local anchor = opts.anchor or centre(area)
    -- the largest side that still fits every key; else the smallest, and the least important wait
    local size, cells = min_px, ReachKeys.cells(area, min_px, gap)
    local s = q and math.floor(max_px / q) * q or max_px
    while s >= min_px do
        local c = ReachKeys.cells(area, s, gap)
        if #c >= math.max(#keys, opts.count or 0) then size, cells = s, c break end
        s = s - (q or math.max(1, math.floor(s * 0.04)))
    end
    size = math.floor(size)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, c in ipairs(cells) do
        x0, y0, x1, y1 = math.min(x0, c.x), math.min(y0, c.y), math.max(x1, c.x + size), math.max(y1, c.y + size)
    end
    local box = #cells > 0 and { x = x0, y = y0, w = x1 - x0, h = y1 - y0 } or nil
    local function comfort(c) return (c.x + size / 2 - anchor.x) ^ 2 + (c.y + size / 2 - anchor.y) ^ 2 end
    table.sort(cells, function(a, b2) local ca, cb = comfort(a), comfort(b2); if ca ~= cb then return ca < cb end; return a.x < b2.x end)

    -- which keys get a cell: all, or by importance with one cell kept for "more"
    local order = {}
    for i, k in ipairs(keys) do order[i] = { k = k, i = i } end
    local GROUP = { essential = 1, letter = 2, other = 3 }
    table.sort(order, function(a, c)
        local ga, gc = GROUP[a.k.group] or 3, GROUP[c.k.group] or 3
        if ga ~= gc then return ga < gc end
        if (a.k.rank or 0) ~= (c.k.rank or 0) then return (a.k.rank or 0) < (c.k.rank or 0) end
        return a.i < c.i
    end)
    local dropped = {}
    local room = #cells
    local page, pages, essentials = 1, 1, 0
    for _, o in ipairs(order) do if o.k.group == "essential" then essentials = essentials + 1 end end
    local slots = room - 1 - essentials -- for the other keys of a page
    if #order > room and slots > 0 then
        pages = math.ceil((#order - essentials) / slots)
        page = math.max(1, math.min(opts.page or 1, pages))
    end
    if page > 1 then
        local from, here = essentials + (page - 1) * slots, {}
        for i, o in ipairs(order) do
            if i <= essentials or i > from and i <= from + slots then here[#here + 1] = o else dropped[#dropped + 1] = o.k.id end
        end
        order = here
        order[#order + 1] = { k = { id = "more", group = "other", rank = math.huge }, i = math.huge }
    elseif #order > room then
        local keep = math.max(0, room - 1)
        for i = keep + 1, #order do dropped[#dropped + 1] = order[i].k.id end
        for i = #order, keep + 1, -1 do order[i] = nil end
        if room > 0 then order[#order + 1] = { k = { id = "more", group = "other", rank = math.huge }, i = math.huge } end
    end

    local out = {}
    -- spare room is not wasted: the space bar takes up to 3 cells side by side, as near the thumb
    -- as such a run exists (chosen first, so no other key sits in its way)
    local spare = page > 1 and 0 or #cells - #order
    local has_space = false
    for _, o in ipairs(order) do if o.k.id == " " then has_space = true end end
    local reserved = {}
    if has_space and spare > 0 then
        local want = 1 + math.min(spare, 2)
        local at = {}
        for _, c in ipairs(cells) do at[c.y .. ":" .. c.x] = c end
        local function run(c, n)
            local list = { c }
            for k = 1, n - 1 do
                local nx = at[c.y .. ":" .. (c.x + k * (size + gap))]
                    or at[c.y .. ":" .. (c.x + k * (size + gap) + 1)] or at[c.y .. ":" .. (c.x + k * (size + gap) - 1)]
                if not nx then return nil end
                list[#list + 1] = nx
            end
            return list
        end
        for n = want, 2, -1 do
            for _, c in ipairs(cells) do -- most comfortable first
                local r = run(c, n)
                if r then
                    for _, rc in ipairs(r) do reserved[rc] = true end
                    out[#out + 1] = { id = " ", x = r[1].x, y = r[1].y, w = n * size + (n - 1) * gap, h = size }
                    break
                end
            end
            if #out > 0 then break end
        end
    end
    local free = {}
    for _, c in ipairs(cells) do if not reserved[c] then free[#free + 1] = c end end
    local next_cell = 1
    local function take(n)
        local list = {}
        while #list < n and next_cell <= #free do list[#list + 1] = free[next_cell]; next_cell = next_cell + 1 end
        return list
    end
    local groups = { essential = {}, letter = {}, other = {} }
    for _, o in ipairs(order) do
        if not (o.k.id == " " and #out > 0) then table.insert(groups[o.k.group] or groups.other, o.k) end
    end
    for _, k in ipairs(groups.essential) do
        local o
        for _, other in ipairs(out) do if k.beside and other.id == k.beside then o = other end end
        if o then -- the nearest free cell comes first
            local best, least
            for i = next_cell, #free do
                local d = (free[i].x - o.x) ^ 2 + (free[i].y - o.y) ^ 2
                if not least or d < least then best, least = i, d end
            end
            if best then table.insert(free, next_cell, table.remove(free, best)) end
        end
        local c = take(1)[1]
        if c then out[#out + 1] = { id = k.id, x = c.x, y = c.y, w = size, h = size } end
    end
    if page > 1 then
        local more = table.remove(free) -- where it stands on the first page, which is full
        out[#out + 1] = { id = "more", x = more.x, y = more.y, w = size, h = size }
        local hx, hy = area.from_right == false and b.x or b.x + b.w, b.y + b.h
        local rest, list = {}, {}
        for i = next_cell, #free do rest[#rest + 1] = free[i] end
        local function far(c) return (c.x + size / 2 - hx) ^ 2 + (c.y + size / 2 - hy) ^ 2 end
        table.sort(rest, function(a, c) local fa, fc = far(a), far(c) if fa ~= fc then return fa < fc end return a.x < c.x end)
        for _, name in ipairs{ "letter", "other" } do
            for _, k in ipairs(groups[name]) do if k.id ~= "more" then list[#list + 1] = k end end
        end
        for i = #rest, #list + 1, -1 do rest[i] = nil end
        table.sort(rest, function(a, c) if a.y ~= c.y then return a.y < c.y end return a.x < c.x end)
        for i, k in ipairs(list) do out[#out + 1] = { id = k.id, x = rest[i].x, y = rest[i].y, w = size, h = size } end
        return { size = size, box = box, keys = out, dropped = dropped, spare = 0, page = page, pages = pages }
    end
    -- letters: the next most comfortable cells, filled in reading order so the layout's order holds
    local lcells = take(#groups.letter)
    table.sort(lcells, function(a, c) if a.y ~= c.y then return a.y < c.y end return a.x < c.x end)
    for i, k in ipairs(groups.letter) do
        local c = lcells[i]
        if c then out[#out + 1] = { id = k.id, x = c.x, y = c.y, w = size, h = size } end
    end
    for _, k in ipairs(groups.other) do
        local c = take(1)[1]
        if c then out[#out + 1] = { id = k.id, x = c.x, y = c.y, w = size, h = size } end
    end
    return { size = size, box = box, keys = out, dropped = dropped, spare = #free - next_cell + 1, page = page, pages = pages }
end

return ReachKeys
