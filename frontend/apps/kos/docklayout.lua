-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Dock layout: where the tool windows, the centre and the floating windows go, the way IntelliJ
arranges them. Pure geometry: no widgets, no state, tested on a desktop Lua (tests/kos/docktest.lua).

    ┌─┬──────┬───────────────┬──────┬─┐
    │s│ left │    centre     │ right│s│   s = stripe: one button per docked window
    │ │      │ (split tree)  │      │ │
    │ ├──────┴───────────────┴──────┤ │   + floating windows above everything
    │ │ bottom                      │ │
    └─┴─────────────────────────────┴─┘

When the screen is too narrow for a side dock and the centre together, the dock goes under the centre instead, so
nothing is covered. Only when there is no height for that either does it become a drawer over the centre.
]]

local DockLayout = {}

DockLayout.SIDES = { "left", "right", "bottom" }
DockLayout.SIZES = { left = 0.3, right = 0.3, bottom = 0.35, left_low = 0.4, right_low = 0.4 } -- _low: under the centre

local function rect(x, y, w, h)
    return { x = math.floor(x), y = math.floor(y), w = math.max(0, math.floor(w)), h = math.max(0, math.floor(h)) }
end

local function clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end

--- Pure: the rectangles of one layout.
-- @param area { x, y, w, h } the space the workspace may use
-- @param s {
--   stripe, divider, min = px,               -- stripe width, gap between windows, smallest window side
--   stripes = { left = bool, right = bool }, -- which stripes are shown
--   open = { left = bool, right = bool, bottom = bool },
--   sizes = { left = 0..1, right = 0..1, bottom = 0..1 },
--   center = bool,                           -- is there anything in the centre?
--   keyboard = { side = "bottom"|"left"|"right", h = px|nil } or nil }
-- @return { stripes = {side→rect}, docks = {side→{rect, overlay, low}}, center = rect, keyboard = rect|nil,
--   dividers = {{side, rect, along = "x"|"y", key, inner}} }  -- dragging one sets sizes[key] = sizeAt(edge, inner, p)
function DockLayout.solve(area, s)
    local out = { stripes = {}, docks = {}, dividers = {} }
    local c = rect(area.x, area.y, area.w, area.h)
    local gap, min = s.divider or 0, s.min or 1
    -- s.q: every window begins on a line of the grid (apps/kos/ui/grid.lua); the gap lies before that line. The nearest line, not beyond `least`.
    local function line(p, least) return s.q and math.max(least, math.floor(p / s.q + 0.5) * s.q) or p end
    local sizes = s.sizes or {}

    -- The keyboard lies along the bottom, or (below) under the window docked on its side.
    local kb, kb_h = s.keyboard, 0
    if kb then
        kb_h = clamp(kb.h or math.floor(c.h * 0.35), 0, math.floor(c.h * 0.6))
        local w = math.floor(c.w * math.max(0.4, sizes[kb.side] or 0))
        local under_dock = kb.side ~= "bottom" and s.open and s.open[kb.side] and c.w - w - gap - 2 * (s.stripe or 0) >= min
        if under_dock then
            sizes = { left = sizes.left, right = sizes.right, bottom = sizes.bottom }
            sizes[kb.side] = math.max(0.4, sizes[kb.side] or 0)
        else
            out.keyboard = rect(c.x, c.y + c.h - kb_h, c.w, kb_h)
            c.h = c.h - kb_h
            kb = nil
        end
    end

    local stripes = s.stripes or {}
    if stripes.left then
        out.stripes.left = rect(c.x, c.y, s.stripe, c.h)
        c.x, c.w = c.x + s.stripe, c.w - s.stripe
    end
    if stripes.right then
        out.stripes.right = rect(c.x + c.w - s.stripe, c.y, s.stripe, c.h)
        c.w = c.w - s.stripe
    end

    local open = s.open or {}
    if open.bottom then
        local h = math.max(min, math.floor(c.h * (sizes.bottom or DockLayout.SIZES.bottom)))
        h = c.y + c.h - line(c.y + c.h - h, c.y)
        if c.h - h - gap >= min then
            out.docks.bottom = { rect = rect(c.x, c.y + c.h - h, c.w, h) }
            table.insert(out.dividers, { side = "bottom", key = "bottom", edge = "bottom", along = "y",
                inner = rect(c.x, c.y, c.w, c.h), rect = rect(c.x, c.y + c.h - h - gap, c.w, gap) })
            c.h = c.h - h - gap
        else
            h = math.min(h, math.floor(c.h * 0.7))
            out.docks.bottom = { rect = rect(c.x, c.y + c.h - h, c.w, h), overlay = true }
        end
    end
    -- Both side docks are measured against the same width, so opening one never resizes the other.
    local full_w = c.w
    local full_x = c.x
    for _, side in ipairs{ "left", "right" } do
        if open[side] then
            local w = math.max(min, math.floor(full_w * (sizes[side] or DockLayout.SIZES[side])))
            w = side == "left" and line(c.x + w + gap, c.x + gap) - gap - c.x or c.x + c.w - line(c.x + c.w - w, c.x)
            if c.w - w - gap >= min then
                local x = side == "left" and c.x or c.x + c.w - w
                local h = c.h
                if kb and kb.side == side then
                    h = h - kb_h
                    out.keyboard = rect(x, c.y + h, w, kb_h)
                end
                out.docks[side] = { rect = rect(x, c.y, w, h) }
                table.insert(out.dividers, { side = side, key = side, edge = side, along = "x",
                    inner = rect(full_x, c.y, full_w, c.h),
                    rect = rect(side == "left" and x + w or x - gap, c.y, gap, c.h) })
                c.w = c.w - w - gap
                if side == "left" then c.x = c.x + w + gap end
            elseif c.h - math.max(min, math.floor(c.h * (sizes[side .. "_low"] or DockLayout.SIZES[side .. "_low"]))) - gap >= min then
                local key = side .. "_low"
                local h = math.max(min, math.floor(c.h * (sizes[key] or DockLayout.SIZES[key])))
                h = c.y + c.h - line(c.y + c.h - h, c.y)
                out.docks[side] = { rect = rect(c.x, c.y + c.h - h, c.w, h), low = true }
                table.insert(out.dividers, { side = side, key = key, edge = "bottom", along = "y",
                    inner = rect(c.x, c.y, c.w, c.h), rect = rect(c.x, c.y + c.h - h - gap, c.w, gap) })
                c.h = c.h - h - gap
            else
                -- a drawer over the centre; two open drawers share the width
                local other = side == "left" and "right" or "left"
                local most = math.floor(full_w * (open[other] and 0.5 or 0.85))
                w = math.min(math.max(w, math.floor(most * 0.8)), most)
                out.docks[side] = { rect = rect(side == "left" and full_x or full_x + full_w - w, c.y, w, c.h), overlay = true }
            end
        end
    end
    out.center = c
    if kb and not out.keyboard then -- its dock became a drawer after all: along the bottom
        s = setmetatable({ keyboard = { side = "bottom", h = kb.h } }, { __index = s })
        return DockLayout.solve(area, s)
    end
    return out
end

--- Pure: the share of the area a dock gets when its divider is dragged to `p` (x for the side docks, y for the bottom).
function DockLayout.sizeAt(side, inner, p)
    local size
    if side == "left" then size = (p - inner.x) / inner.w
    elseif side == "right" then size = (inner.x + inner.w - p) / inner.w
    else size = (inner.y + inner.h - p) / inner.h end
    return clamp(size, 0.1, 0.8)
end

--- Pure: which edge of the area a dragged window is dropped on: "left", "right", "bottom", "top" (maximize) or nil.
-- `low`: the finger holds the window at its lower edge, so near the bottom it may just be putting it down there.
function DockLayout.edgeAt(area, pos, edge, low)
    if pos.x <= area.x + edge then return "left" end
    if pos.x >= area.x + area.w - edge then return "right" end
    if pos.y >= area.y + area.h - (low and edge / 3 or edge) then return "bottom" end
    if pos.y <= area.y + edge / 3 then return "top" end
end

--- Pure: a floating window's wanted rectangle, made to fit the area. The wanted one is never changed, so a
-- window pushed up by the keyboard or a folded screen returns to its place afterwards.
function DockLayout.fitFloat(area, want, min)
    local w = clamp(want.w, math.min(min, area.w), area.w)
    local h = clamp(want.h, math.min(min, area.h), area.h)
    return rect(clamp(want.x, area.x, area.x + area.w - w), clamp(want.y, area.y, area.y + area.h - h), w, h)
end

--- Pure: where the n-th new floating window opens: a cascade, so none hides another's title bar.
-- `low`: the bars are at the bottom of the windows, so the cascade goes upwards.
function DockLayout.cascade(area, n, step, low)
    local portrait = area.h > area.w
    local w = area.w * (portrait and 0.8 or 0.5)
    local h = area.h * (portrait and 0.5 or 0.7)
    -- Across and down each start again on their own, so windows stay apart also where one way is narrow.
    local function at(free) return free / 4 + n % math.max(1, math.floor(0.75 * free / step)) * step end
    local across, down = at(area.w - w), at(area.h - h)
    return rect(area.x + across, area.y + (low and area.h - h - down or down), w, h)
end

--- Pure: a drag of an edge or corner. `grip` = { l, r, t, b } booleans; the opposite sides stay put.
function DockLayout.resize(r, grip, dx, dy, min)
    local x1, y1, x2, y2 = r.x, r.y, r.x + r.w, r.y + r.h
    if grip.l then x1 = math.min(x1 + dx, x2 - min) end
    if grip.r then x2 = math.max(x2 + dx, x1 + min) end
    if grip.t then y1 = math.min(y1 + dy, y2 - min) end
    if grip.b then y2 = math.max(y2 + dy, y1 + min) end
    return rect(x1, y1, x2 - x1, y2 - y1)
end

--- Pure: `r` seen through three fingers: scaled around its middle and moved along.
function DockLayout.scale(r, scale, dx, dy, min)
    local w, h = math.max(min, r.w * scale), math.max(min, r.h * scale)
    return rect(r.x + (r.w - w) / 2 + dx, r.y + (r.h - h) / 2 + dy, w, h)
end

--- Pure: n windows as an even grid whose cells are closest to square. Returns columns, rows.
function DockLayout.grid(n, w, h)
    local best_cols, best_score = 1, math.huge
    for cols = 1, n do
        local rows = math.ceil(n / cols)
        local score = math.abs(math.log((w / cols) / (h / rows))) + (cols * rows - n) * 0.3
        if score < best_score then best_cols, best_score = cols, score end
    end
    return best_cols, math.ceil(n / best_cols)
end

--- Pure: places for n floating windows: side by side while each stays usable, a cascade otherwise.
function DockLayout.spread(area, n, gap, min, step, low)
    local cols, rows = DockLayout.grid(n, area.w, area.h)
    local w, h = (area.w - gap * (cols + 1)) / cols, (area.h - gap * (rows + 1)) / rows
    local out = {}
    for i = 0, n - 1 do
        out[i + 1] = w >= min and h >= min
            and rect(area.x + gap + (i % cols) * (w + gap), area.y + gap + math.floor(i / cols) * (h + gap), w, h)
            or DockLayout.cascade(area, i, step, low)
    end
    return out
end

--- Pure: the edge or corner of `r` under `pos`, or nil. Below its upper edge begins the title bar, which moves the window.
-- `low`: the bar is at the lower edge instead; all is the other way up, and the lower corners stay a little larger.
function DockLayout.gripAt(r, pos, edge, corner, low)
    if low then
        local g = DockLayout.gripAt(r, { x = pos.x, y = 2 * r.y + r.h - pos.y }, edge, corner)
        if not g then return nil end
        local b = g.t or (g.l or g.r) and not g.b and pos.y >= r.y + r.h - edge or nil
        return { l = g.l, r = g.r, t = g.b, b = b }
    end
    if pos.x < r.x - edge or pos.x > r.x + r.w + edge or pos.y < r.y - edge or pos.y > r.y + r.h + edge then return nil end
    if pos.y < r.y + edge / 4 then return { t = true, l = pos.x <= r.x + corner or nil, r = pos.x >= r.x + r.w - corner or nil } end
    local low = pos.y >= r.y + r.h - corner
    if low and pos.x >= r.x + r.w - corner then return { r = true, b = true } end
    if low and pos.x <= r.x + corner then return { l = true, b = true } end
    if pos.x >= r.x + r.w - edge then return { r = true } end
    if pos.x <= r.x + edge then return { l = true } end
    if pos.y >= r.y + r.h - edge then return { b = true } end
end

--- Pure: window rectangle ↔ shares of the area, so a saved place fits any screen.
function DockLayout.toShares(area, r)
    return { x = (r.x - area.x) / area.w, y = (r.y - area.y) / area.h, w = r.w / area.w, h = r.h / area.h }
end
function DockLayout.fromShares(area, s)
    local e = 0.001 -- a share of a whole pixel gives that pixel back, not the one before it
    return rect(area.x + s.x * area.w + e, area.y + s.y * area.h + e, s.w * area.w + e, s.h * area.h + e)
end

local function apart(a, b, gap)
    return a.x + a.w + gap <= b.x or b.x + b.w + gap <= a.x or a.y + a.h + gap <= b.y or b.y + b.h + gap <= a.y
end

--- Pure: the place nearest to `want` where a window of its size hides none of `taken`, or nil.
function DockLayout.freeSpot(area, taken, want, gap)
    local xs, ys = { want.x, area.x, area.x + area.w - want.w }, { want.y, area.y, area.y + area.h - want.h }
    for _, t in ipairs(taken) do
        xs[#xs + 1], xs[#xs + 2] = t.x - gap - want.w, t.x + t.w + gap
        ys[#ys + 1], ys[#ys + 2] = t.y - gap - want.h, t.y + t.h + gap
    end
    local best, best_d
    for _, x in ipairs(xs) do
        for _, y in ipairs(ys) do
            local r = rect(x, y, want.w, want.h)
            local ok = r.x >= area.x and r.y >= area.y and r.x + r.w <= area.x + area.w and r.y + r.h <= area.y + area.h
            for _, t in ipairs(taken) do ok = ok and apart(r, t, gap) end
            local d = (r.x - want.x) ^ 2 + (r.y - want.y) ^ 2
            if ok and (not best_d or d < best_d) then best, best_d = r, d end
        end
    end
    return best
end

--- Pure: makes room for a new floating window, as a puzzle does for a new piece.
-- `taken`: the windows on the screen; `want`: where the new one would go; `min`: no side gets shorter than this.
-- Returns the new window's place and the others' places, in order, or nil when they can't all be seen at once.
-- First a free spot. Then the others are pushed together towards one side, all by the same measure, so they keep their
-- arrangement. Last, an even grid.
function DockLayout.makeRoom(area, taken, want, gap, min)
    want = DockLayout.fitFloat(area, want, min)
    local spot = DockLayout.freeSpot(area, taken, want, gap)
    if spot then return spot, taken end
    local best, best_loss
    for _, side in ipairs{ "right", "left", "bottom", "top" } do
        local across = side == "right" or side == "left"
        local new, rest = rect(want.x, want.y, want.w, want.h), rect(area.x, area.y, area.w, area.h)
        if across then
            rest.w = area.w - want.w - gap
            new.x = side == "right" and area.x + area.w - want.w or area.x
            if side == "left" then rest.x = area.x + want.w + gap end
        else
            rest.h = area.h - want.h - gap
            new.y = side == "bottom" and area.y + area.h - want.h or area.y
            if side == "top" then rest.y = area.y + want.h + gap end
        end
        local fx, fy = rest.w / area.w, rest.h / area.h
        local out, ok = {}, fx > 0 and fy > 0
        for i, t in ipairs(taken) do
            local r = rect(rest.x + (t.x - area.x) * fx, rest.y + (t.y - area.y) * fy, t.w * fx, t.h * fy)
            ok = ok and r.w >= min and r.h >= min
            -- Windows that lay over each other before would still do so: only the grid helps.
            for j = 1, i - 1 do ok = ok and apart(r, out[j], 0) end
            out[i] = r
        end
        local loss = 1 - fx * fy
        if ok and (not best or loss < best_loss) then best, best_loss = { new, out }, loss end
    end
    if best then return best[1], best[2] end
    local cells = DockLayout.spread(area, #taken + 1, gap, min, 1)
    for i, c in ipairs(cells) do
        for j = 1, i - 1 do if not apart(c, cells[j], 0) then return nil end end
    end
    return table.remove(cells), cells
end

--- Pure: n places of one size side by side, none shorter than `least` on a side and as square as they can be; nil when there is no such grid.
function DockLayout.cells(area, n, gap, least)
    local best, side
    for cols = 1, n do
        local rows = math.ceil(n / cols)
        local w, h = (area.w - gap * (cols - 1)) / cols, (area.h - gap * (rows - 1)) / rows
        if math.min(w, h) >= least and (not side or math.min(w, h) > side) then best, side = { cols, w, h }, math.min(w, h) end
    end
    if not best then return nil end
    local out, cols, w, h = {}, unpack(best)
    for i = 0, n - 1 do out[i + 1] = rect(area.x + (i % cols) * (w + gap), area.y + math.floor(i / cols) * (h + gap), w, h) end
    return out
end

-- The sizes of `wants` times f, but no side below `least` (one that wants less keeps that), packed round the first one: each goes to the free
-- place nearest to its own. The first stays where it is when that works, else in the nearest corner or at the nearest edge. nil: no room.
local function pack(area, wants, f, least, line)
    local size, sum = {}, 0
    for i, r in ipairs(wants) do
        local w, h = math.max(math.min(r.w, least), r.w * f), math.max(math.min(r.h, least), r.h * f)
        size[i] = f == 1 and r or DockLayout.fitFloat(area, rect(r.x + (r.w - w) / 2, r.y + (r.h - h) / 2, w, h), 1)
        sum = sum + w * h
    end
    if sum > area.w * area.h * 1.001 then return end
    local one, rest = size[1], {}
    local starts = {}
    for _, x in ipairs{ one.x, area.x, area.x + area.w - one.w } do for _, y in ipairs{ one.y, area.y, area.y + area.h - one.h } do
        starts[#starts + 1] = { x, y, (x - one.x) ^ 2 + (y - one.y) ^ 2, #starts }
    end end
    table.sort(starts, function(a, b) if a[3] ~= b[3] then return a[3] < b[3] end return a[4] < b[4] end)
    for i = 2, #size do rest[i - 1] = i end
    local large = { unpack(rest) }
    table.sort(large, function(a, b)
        local p, q = size[a].w * size[a].h, size[b].w * size[b].h
        if p ~= q then return p > q end
        return a < b
    end)
    for k, at in ipairs(starts) do if k == 1 or at[3] > 0 then
        for _, order in ipairs{ rest, large } do
            local out, taken = {}, {}
            local function put(i, r)
                local l = line(r) -- on the lines, where that touches nobody
                for _, t in ipairs(taken) do if not apart(l, t, 0) then l = r break end end
                out[i], taken[#taken + 1] = l, l
            end
            put(1, rect(at[1], at[2], one.w, one.h))
            for _, i in ipairs(order) do
                local l = line(size[i])
                local spot = DockLayout.freeSpot(area, taken, l, 0) or DockLayout.freeSpot(area, taken, size[i], 0)
                if not spot then out = nil break end
                put(i, spot)
            end
            if out then return out end
        end
    end end
end

-- Each takes what is left free beside it, up to the size it wants.
local function grow(area, wants, list)
    for i, r in ipairs(list) do
        for _, k in ipairs{ { "x", "w", "y", "h" }, { "y", "h", "x", "w" } } do
            local x, w, y, h = unpack(k)
            local need = math.min(wants[i][w], area[w])
            if r[w] < need then
                local lo, hi = area[x], area[x] + area[w]
                for j, o in ipairs(list) do if j ~= i and o[y] < r[y] + r[h] - 0.5 and r[y] < o[y] + o[h] - 0.5 then
                    if o[x] + o[w] <= r[x] + 0.5 then lo = math.max(lo, o[x] + o[w]) elseif o[x] >= r[x] + r[w] - 0.5 then hi = math.min(hi, o[x]) end
                end end
                need = math.min(need, hi - lo)
                if need > r[w] then
                    r[x] = clamp(r[x], math.max(lo, r[x] + r[w] - need), hi - need)
                    r[w] = need
                end
            end
        end
    end
    return list
end

--- Pure: windows are fermions (masih, 2027-01-01): no two of them in the same place. `wants`: where each would like to be and how large; the one
-- that was put somewhere last comes first and keeps its place when it can. Each gets the room it needs and the others are packed around it (masih,
-- 18:16), no equal cells; where that is more than there is, all get smaller by the same measure, down to `least` (buttons are icons alone then),
-- and take what stays free. Returns their places; the last ones get none (false) when the area can't hold all. Nothing is remembered here: when
-- one goes, the others are where they want to be again. line(r): optional, r on the lines of the grid. least: optional, smaller than min.
function DockLayout.settle(area, wants, gap, min, line, least)
    line, least = line or function(r) return rect(r.x, r.y, r.w, r.h) end, least or min
    local out = {}
    for i, want in ipairs(wants) do out[i] = line(DockLayout.fitFloat(area, want, want.min or min)) end
    for n = #out, 1, -1 do
        local all = { unpack(out, 1, n) }
        local got = pack(area, all, 1, least, line)
        if not got then
            local lo, hi = 0, 1
            got = pack(area, all, 0, least, line)
            for _ = 1, got and 6 or 0 do
                local f = (lo + hi) / 2
                local p = pack(area, all, f, least, line)
                if p then got, lo = p, f else hi = f end
            end
            if not got then -- so many that only an even grid holds them, each in the cell nearest to it
                local cells = DockLayout.cells(area, n, gap, least)
                got = cells and {}
                for i = 1, cells and n or 0 do
                    local best, near
                    for j, c in ipairs(cells) do
                        local d = (c.x + c.w / 2 - out[i].x - out[i].w / 2) ^ 2 + (c.y + c.h / 2 - out[i].y - out[i].h / 2) ^ 2
                        if not near or d < near then best, near = j, d end
                    end
                    got[i] = table.remove(cells, best)
                end
            end
            if got then grow(area, all, got) end
        end
        if got then
            for i = n + 1, #out do got[i] = false end
            return got
        end
    end
    return out
end

--- Pure: the parts of `r` that none of `covers` hides, as rectangles that don't overlap each other. Left to right in
-- rows as long as the covers allow; {} when nothing is left.
function DockLayout.visible(r, covers)
    local parts = r.w > 0 and r.h > 0 and { rect(r.x, r.y, r.w, r.h) } or {}
    for _, c in ipairs(covers) do
        local left = {}
        for _, p in ipairs(parts) do
            local x1, y1 = math.max(p.x, c.x), math.max(p.y, c.y)
            local x2, y2 = math.min(p.x + p.w, c.x + c.w), math.min(p.y + p.h, c.y + c.h)
            if x1 >= x2 or y1 >= y2 then
                left[#left + 1] = p
            else
                if y1 > p.y then left[#left + 1] = rect(p.x, p.y, p.w, y1 - p.y) end
                if x1 > p.x then left[#left + 1] = rect(p.x, y1, x1 - p.x, y2 - y1) end
                if x2 < p.x + p.w then left[#left + 1] = rect(x2, y1, p.x + p.w - x2, y2 - y1) end
                if y2 < p.y + p.h then left[#left + 1] = rect(p.x, y2, p.w, p.y + p.h - y2) end
            end
        end
        parts = left
    end
    return parts
end

return DockLayout
