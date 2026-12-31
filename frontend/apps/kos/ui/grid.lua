--[[--
The one grid of UniOS: every part stands on it, so that no two parts are out of line with each other (masih, 2026-12-31), and the
grid itself is drawn, as a very fine dashed line, straight here and round or bent where a page packs its parts that way.

A cell is one quantum wide and high (apps/kos/ui/quantum.lua). The first cell begins in the upper left corner of the screen; what is
left over lies at the right side and in the bar at the lower end. In a cell everything begins at the same distance from its left line.

    Grid.map()                 the shape of the space: nil = flat, or a map of ui/manifold.lua (toScreen, toSource). The only place that says
                               it: it is the map that places what one sees, so the lines are never beside the things that stand on them.
    Grid.near(px, q), down(px, q), up(px, q)   pure: the line nearest to px, before it, after it
    Grid.inset()               where a word or an icon begins in its cell, in pixels: an icon of 24 dp has it on both sides
    Grid.rect(r, w, h, edges)  a window: its edges on the lines, inside w x h, never smaller than r; edges = each to the nearest line

How it is drawn. Every icon is one point, its centre of mass (ui/mass.lua). Where an icon is painted it says where that point is:

    Grid.point(bb, x, y, signs)       painted into bb: the point at x, y, and a few places that tell later whether it is still there
    Grid.lines(points)                pure: { { "u"|"v", place, from, to }, … }: the lines on which at least two of them stand
    Grid.draw(out, ground, page, r)   the last step to the screen (ui/sky.lua): the dashes, only where the bare ground is, so they
                                      lie behind everything, in every program, and never touch a letter
    Grid.seat(map, x, y, size)        pure: where a thing of the flat page is seen on a bent one, and how large: x, y, size. Icons are not
                                      deformed; the quantum at that place is the measure of their size
    Grid.always(id, at, from, to)     a line that is drawn even when nothing stands on it: at(t) → x, y on the screen, t from … to in pixels
                                      along it, for example the arc of a thumb; without `at` it is gone again. With a fifth value,
                                      { { x, y }, … }, it is drawn as long as two things stand at these places
    Grid.circle(id, cx, cy, r, stands)  the arc of a circle on which these things stand, from the first to the last of them
    Grid.shown()                      is it drawn: not over a page of a book, not on paper (e-ink)

A line has no corner and no break: it is the picture of a straight line through the one map, which has every derivative.
What was painted over counts no more: its pixels are others now. A line belongs to the window its points stand in.
Programs do nothing for it: windows, rows, button rows and lists place their parts on it by themselves.
Setting kos_grid = false: the lines are not drawn; the places stay.  Test: tools/windowTests/run.sh grid
]]

local Quantum = require("apps/kos/ui/quantum")

local Grid = {}

function Grid.map()
    local LensView = package.loaded["apps/kos/lensview"]
    if not LensView or not LensView.enabled() then return nil end
    return LensView.active()
end

function Grid.down(px, q) q = q or Quantum.rows(1) return math.floor(px / q + 1e-6) * q end
function Grid.up(px, q) q = q or Quantum.rows(1) return math.ceil(px / q - 1e-6) * q end
function Grid.near(px, q) q = q or Quantum.rows(1) return math.floor(px / q + 0.5) * q end

--- Pure: a part `h` high below what ends at `y`: where it is painted, and where it ends. A line that separates (a few pixels) takes no
-- room, an empty space only what is more than half a row.
function Grid.row(y, h, empty, q)
    q = q or Quantum.rows(1)
    if h <= q / 8 then return y, y end
    if empty then return y, y + (h > q / 2 and Grid.near(h, q) or 0) end
    local rows = math.max(1, math.ceil((h - q / 8) / q)) * q
    return y + (rows > h and math.floor((rows - h) / 2) or 0), y + rows
end

--- A window with a frame of `border` pixels: the frame lies on the lines of the grid, what is in it begins on them.
function Grid.stand(x, w, border, room)
    local q = Quantum.rows(1)
    local at = Grid.near(x + border, q)
    if at + w - border > room and at >= q then at = Grid.down(math.max(0, room - w + 2 * border), q) end
    return at - border
end

--- The width of what lies between the two insets of a window that is as many whole cells wide as `w` needs, at most `most` pixels.
function Grid.content(w, most)
    local i = 2 * Grid.inset()
    return math.max(Quantum.rows(1), math.min(Grid.up(w + i), Grid.down(most))) - i
end

function Grid.inset() return (1 + Quantum.padding()) * Quantum.px() end

function Grid.rect(r, w, h, edges)
    local q = Quantum.rows(1)
    if edges then -- a size somebody chose with the finger: each edge goes to the line nearest to it
        local x, y = math.max(0, Grid.near(r.x)), math.max(0, Grid.near(r.y))
        r = { x = x, y = y, w = math.max(q, Grid.near(r.x + r.w) - x), h = math.max(q, Grid.near(r.y + r.h) - y) }
    end
    local out = { w = math.min(Grid.up(r.w), Grid.down(w)), h = r.h }
    out.x = math.max(0, math.min(Grid.near(r.x), Grid.down(w - out.w)))
    out.y = r.y
    if h then
        out.h = math.min(Grid.up(r.h), Grid.down(h))
        out.y = math.max(0, math.min(Grid.near(r.y), Grid.down(h - out.h)))
    end
    return out, q
end

---------------------------------------------------------------- the lines

--- What stands on one screen. A corridor has its own (apps/kos/corridor.lua).
function Grid.fresh() return { points = {}, order = {}, at = 0, kept = {} } end
Grid.now = Grid.fresh()
local MOST = 500 -- the oldest makes room for the newest

local function pixel(bb, x, y)
    if x < 0 or y < 0 or x >= bb:getWidth() or y >= bb:getHeight() then return -1 end
    local px, py = bb:getPhysicalCoordinates(x, y)
    return tonumber(require("ffi").cast("uint32_t *", bb.data)[py * (tonumber(bb.stride) / 4) + px])
end

--- signs = { { x, y }, … }: places whose colour tells later whether this picture is still there; the first one has ink.
function Grid.point(bb, x, y, signs)
    local Screen = require("device").screen
    if bb ~= Screen.bb and bb ~= Screen.full_bb or bb:getType() ~= require("ffi/blitbuffer").TYPE_BBRGB32 then return end -- a picture that is kept is not seen yet
    local r = require("apps/kos/subscreen").where()
    local dx, dy = r and r.x or 0, r and r.y or 0
    local p = { x + dx, y + dy }
    for i, m in ipairs(signs) do
        local sx, sy = math.floor(m[1]) + dx, math.floor(m[2]) + dy
        p[i + 2] = { sx, sy, pixel(bb, sx, sy) }
    end
    local points, order = Grid.now.points, Grid.now.order
    local close = Quantum.rows(1) * 0.4 -- two icons never stand so close: the older one is gone
    for k, o in pairs(points) do
        if math.abs(o[1] - p[1]) < close and math.abs(o[2] - p[2]) < close then points[k] = nil end
    end
    local key = math.floor(p[1]) * 65536 + math.floor(p[2])
    if not points[key] then
        local at = Grid.now.at % MOST + 1
        Grid.now.at = at
        if order[at] then points[order[at]] = nil end
        order[at] = key
    end
    points[key] = p
end

function Grid.seat(map, x, y, size)
    if not map then return x, y, size end
    local sx, sy = map:toScreen(x, y)
    if not sx then return nil end
    return sx, sy, size * require("apps/kos/ui/manifold").scale(map, x, y, size) -- never larger than on the flat page (masih, 2026-12-31)
end

function Grid.always(id, at_t, from, to, stands) Grid.now.kept[id] = at_t and { at_t, from, to, stands } or nil end

function Grid.circle(id, cx, cy, r, stands)
    local from, to = math.huge, -math.huge
    for _i, s in ipairs(stands) do
        local a = math.atan2(cy - s[2], s[1] - cx) -- upwards from the right; the hand reaches over the upper half
        if a < -math.pi / 2 then a = a + 2 * math.pi end
        from, to = math.min(from, a), math.max(to, a)
    end
    if #stands < 2 then return Grid.always(id) end
    Grid.always(id, function(t) return cx + r * math.cos(t / r), cy - r * math.sin(t / r) end, from * r, to * r, stands)
end

function Grid.lines(list, near)
    near = near or 3
    local out = {}
    for _i, axis in ipairs{ "u", "v" } do
        local i, j = axis == "u" and 1 or 2, axis == "u" and 2 or 1
        local sorted = { unpack(list) }
        table.sort(sorted, function(a, b) return a[i] < b[i] or a[i] == b[i] and a[j] < b[j] end)
        local from = 1
        while from <= #sorted do
            local to, sum, lo, hi = from, 0, math.huge, -math.huge
            while sorted[to] and sorted[to][i] - sorted[from][i] <= near do
                sum, lo, hi = sum + sorted[to][i], math.min(lo, sorted[to][j]), math.max(hi, sorted[to][j])
                to = to + 1
            end
            if hi - lo > near then out[#out + 1] = { axis, math.floor(sum / (to - from)), lo, hi } end
            from = to
        end
    end
    return out
end

function Grid.shown()
    if G_reader_settings:isFalse("kos_grid") or require("device"):hasEinkScreen() then return false end
    local stack = require("ui/uimanager")._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w.name == "ReaderUI" then return false end
        if w.covers_fullscreen then return true end
    end
    return true
end

-- The windows that lie on the page, the lowest first: a line belongs to the one its points stand in and does not go on in another.
local function windows(w, h)
    local out, stack, first = {}, require("ui/uimanager")._window_stack, 1
    for i = #stack, 1, -1 do if stack[i].widget.covers_fullscreen then first = i break end end
    local function add(d)
        if d and d.x and d.w and d.h and d.w > 0 and d.h > 0 and (d.w < w or d.h < h) then out[#out + 1] = d end
    end
    local Corridor = package.loaded["apps/kos/corridor"]
    if Corridor then for _i, d in ipairs(Corridor.places()) do add(d) end end -- they have lines of their own
    for i = first, #stack do
        local win = stack[i].widget
        if win.workspace then win = win.workspace end
        if win.floats and win.isVisible then
            for _j, pane in ipairs(win.floats) do if win:isVisible(pane) then add(pane.rect) end end
        elseif i > first and not win.invisible then
            local d = win.card or win.dialog_frame and win.dialog_frame.dimen or win.movable and win.movable.dimen
            local part = win
            for _j = 1, 6 do -- the first ground in it that is smaller than the screen
                if d or type(part) ~= "table" then break end
                if part.background and part.dimen then d = part.dimen end
                part = part[1]
            end
            add(d or win.dimen)
        end
    end
    return out
end

--- `out`, `ground`: the picture for the screen and the bare background, 32 bits, as they lie in memory; `page`: what the programs
-- painted; r = the part that is new. ground = nil: into the page itself, as a corridor does, whose picture is only a part of a page.
function Grid.draw(out, ground, page, r)
    local points, kept = Grid.now.points, Grid.now.kept
    if Grid.now.at == 0 and not next(kept) or not Grid.shown() then return end
    local ffi, bit = require("ffi"), require("bit")
    local tobit, band, bor, rshift, floor = bit.tobit, bit.band, bit.bor, bit.rshift, math.floor
    local o, g = ffi.cast("int32_t *", out.data), ground and ffi.cast("int32_t *", ground.data)
    local os, gs = tonumber(out.stride) / 4, ground and tonumber(ground.stride) / 4
    local w, h = out.w, out.h
    local wide, high = out:getWidth(), out:getHeight()
    local ink = require("device").screen.night_mode and rshift(0xFCFCFC, 2) or 0
    local plain -- the empty page as programs paint it (ui/sky.lua)
    if not ground then
        plain = require("apps/kos/ui/sky").turned(page) and 0 or 0xFFFFFF
        ink = plain == 0 and rshift(0xFCFCFC, 2) or 0
    end
    local function faint(c) -- a quarter of the way from the ground to the colour of the letters
        return bor(band(c, 0xFF000000), band(c, 0xFFFFFF) - rshift(band(c, 0xFCFCFC), 2) + ink)
    end
    local function bare(x, y)
        if x < 0 or y < 0 or x >= w or y >= h then return true end
        if plain then
            local p = band(o[y * os + x], 0xFFFFFF)
            return p == plain or p == faint(plain)
        end
        local c, s = o[y * os + x], g[y * gs + x]
        return c == s or c == faint(s)
    end
    local function same(now, before) -- a dot of a line may lie there meanwhile
        if now == before or not plain then return now == before end
        now, before = band(now, 0xFFFFFF), band(before, 0xFFFFFF)
        return (now == plain or now == faint(plain)) and (before == plain or before == faint(plain))
    end
    local map = Grid.map()
    -- the points that are still there, each with the window it stands in
    local rects = windows(wide, high)
    local function owner(x, y)
        for i = #rects, 1, -1 do
            local d = rects[i]
            if x >= d.x and y >= d.y and x < d.x + d.w and y < d.y + d.h then return i end
        end
        return 0
    end
    local groups = {}
    for _key, p in pairs(points) do
        local there = true
        for i = 3, #p do
            local m = p[i]
            if not map then there = there and same(pixel(page, m[1], m[2]), m[3])
            elseif i == 3 then
                local x, y = map:toScreen(m[1], m[2])
                if x and x >= 0 and y >= 0 and x < wide and y < high then
                    local px, py = out:getPhysicalCoordinates(floor(x), floor(y))
                    there = not bare(px, py)
                else there = false end
            end
        end
        if there then
            local who = owner(p[1], p[2])
            groups[who] = groups[who] or {}
            table.insert(groups[who], p)
        end
    end
    local Manifold, Quantum = require("apps/kos/ui/manifold"), require("apps/kos/ui/quantum")
    local clear = math.max(2, floor(Quantum.px() * 0.6)) -- so far from every ink
    local rx, ry, rX, rY = r.x, r.y, r.x + r.w, r.y + r.h
    local turned, one = out:getRotation() ~= 0, #rects == 0
    local function dot(x, y, who)
        if x < 0 or y < 0 or x >= wide or y >= high then return end
        local px, py = x, y
        if turned then px, py = out:getPhysicalCoordinates(x, y) end
        if px < rx or py < ry or px >= rX or py >= rY or not one and owner(x, y) ~= who then return end
        if bare(px, py) and bare(px - clear, py) and bare(px + clear, py) and bare(px, py - clear) and bare(px, py + clear) then
            if not plain then o[py * os + px] = faint(g[py * gs + px])
            elseif band(o[py * os + px], 0xFFFFFF) == plain then o[py * os + px] = faint(o[py * os + px]) end
        end
    end
    local half = math.max(2, floor(Quantum.px() / 2))
    local function curve(place, from, to, who)
        for _j, d in ipairs(Manifold.dashes(place, from, to, 2 * half)) do
            local steps = math.max(1, math.ceil(math.max(math.abs(d[3] - d[1]), math.abs(d[4] - d[2]))))
            for k = 0, steps - 1 do
                dot(floor(d[1] + (d[3] - d[1]) * k / steps), floor(d[2] + (d[4] - d[2]) * k / steps), who)
            end
        end
    end
    for who, list in pairs(groups) do for _i, l in ipairs(Grid.lines(list)) do
        if not map then -- straight: the same dashes without a table for each
            local place = l[2]
            for t = floor(l[3]), floor(l[4]) do
                if t % (2 * half) < half then
                    if l[1] == "u" then dot(place, t, who) else dot(t, place, who) end
                end
            end
        else
            curve(Manifold.line(map, l[1], l[2]), l[3], l[4], who)
        end
    end end
    for _id, k in pairs(kept) do
        local who, seen = 0, 0
        for _i, s in ipairs(k[4] or {}) do -- drawn as long as at least two of its things are seen, in the window they stand in
            for g_, list in pairs(groups) do for _j, p in ipairs(list) do
                if math.abs(p[1] - s[1]) < 3 and math.abs(p[2] - s[2]) < 3 then who, seen = g_, seen + 1 end
            end end
        end
        if not k[4] or seen >= 2 then curve(k[1], k[2], k[3], who) end
    end
end

return Grid
