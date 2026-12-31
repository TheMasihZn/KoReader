-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The one grid of UniOS: every part stands on it, so that no two parts are out of line with each other (masih, 2026-12-31), and the
grid itself is drawn: one dot where four cells meet, no line (masih, 2026-12-31, 13:06), also where a page packs its parts bent or round.
A dot that comes too near to another one, or to anything else, is not seen.

A cell is one quantum wide and high (apps/kos/ui/quantum.lua). The first cell begins in the upper left corner of the screen; what is
left over lies at the right side and in the bar at the lower end. In a cell everything begins at the same distance from its left line.

    Grid.map()                 the shape of the space: nil = flat, or a map of ui/manifold.lua (toScreen, toSource). The only place that says
                               it: it is the map that places what one sees, so the lines are never beside the things that stand on them.
    Grid.near(px, q), down(px, q), up(px, q)   pure: the line nearest to px, before it, after it
    Grid.inset()               where a word or an icon begins in its cell, in pixels: an icon of 24 dp has it on both sides
    Grid.rect(r, w, h, edges)  a window: its edges on the lines, inside w x h, never smaller than r; edges = each to the nearest line

How it is drawn. Every icon is one point, its centre of mass (ui/mass.lua). Where an icon is painted it says where that point is:

    Grid.point(bb, x, y, signs)       painted into bb: the point at x, y, and a few places that tell later whether it is still there
    Grid.dots(points, far)            pure: { { x, y }, … }: the middle of every four cells of which at least three hold something
    Grid.apart(dots, d)               pure: those that are seen: none nearer than d to one before it
    Grid.size()                       how large a dot is: what the eye still sees at 30 cm, one minute of arc, 0.09 mm
    Grid.draw(out, ground, page, r)   the last step to the screen (ui/sky.lua): the dots, only where the bare ground is, so they
                                      lie behind everything, in every program; one Grid.inset() round a dot stays empty
    Grid.seat(map, x, y, size)        pure: where a thing of the flat page is seen on a bent one, and how large: x, y, size. Icons are not
                                      deformed; the quantum at that place is the measure of their size
    Grid.always(id, dots, stands)     dots, { { x, y }, … }, that nobody has to stand around; without `dots` they are gone again. stands: they
                                      are seen as long as two things stand at these places
    Grid.circle(id, cx, cy, r, stands)  things on a circle: a dot in the middle of the way between each two of them
    Grid.shown()                      is it drawn: not over a page of a book, not on paper (e-ink)

On a bent page a dot goes through the one map, as the things do. What was painted over counts no more: its pixels are others now. A dot belongs
to the window its points stand in.
Programs do nothing for it: windows, rows, button rows and lists place their parts on it by themselves.
Setting kos_grid = false: the dots are not drawn; the places stay.  Test: tools/windowTests/run.sh grid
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
function Grid.fresh() return { points = {}, order = {}, at = 0, kept = {}, seen = {} } end -- seen: the pixels of the dots that are painted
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
    local at = Grid.now.at % MOST + 1
    Grid.now.at, p.at = at, at
    local old = order[at] and points[order[at]]
    if old and old.at == at then points[order[at]] = nil end -- one that was painted again since then has a newer number
    order[at] = key
    points[key] = p
end

function Grid.seat(map, x, y, size)
    if not map then return x, y, size end
    local sx, sy = map:toScreen(x, y)
    if not sx then return nil end
    return sx, sy, size * require("apps/kos/ui/manifold").scale(map, x, y, size) -- never larger than on the flat page (masih, 2026-12-31)
end

function Grid.always(id, dots, stands) Grid.now.kept[id] = dots and { dots, stands } or nil end

function Grid.circle(id, cx, cy, r, stands)
    local angles, dots = {}, {}
    for i, s in ipairs(stands) do
        local a = math.atan2(cy - s[2], s[1] - cx) -- upwards from the right; the hand reaches over the upper half
        angles[i] = a < -math.pi / 2 and a + 2 * math.pi or a
    end
    table.sort(angles)
    for i = 2, #angles do
        local a = (angles[i - 1] + angles[i]) / 2
        dots[i - 1] = { cx + r * math.cos(a), cy - r * math.sin(a) }
    end
    Grid.always(id, #dots > 0 and dots or nil, stands)
end

function Grid.dots(list, far)
    local near = 3
    far = far or Quantum.rows(3) -- things further from each other are no neighbours
    -- which column and which row each of them stands in; in both of them one after the other
    local place, cols, rows = {}, {}, {}
    for axis, lines in ipairs{ cols, rows } do
        local sorted = { unpack(list) }
        table.sort(sorted, function(a, b) return a[axis] < b[axis] end)
        local last
        for _i, p in ipairs(sorted) do
            if not last or p[axis] - last > near then lines[#lines + 1] = {} end
            last = p[axis]
            table.insert(lines[#lines], p)
            place[p] = place[p] or {}
        end
        for _i, line in ipairs(lines) do
            table.sort(line, function(a, b) return a[3 - axis] < b[3 - axis] end)
            for n, p in ipairs(line) do place[p][axis] = { line, n } end
        end
    end
    local out = {}
    for _i, row in ipairs(rows) do for n = 2, #row do
        local a, b = row[n - 1], row[n]
        for step = -1, 1, 2 do -- the cells above these two, and those below; one of the four may be empty
            local y
            for _j, p in ipairs{ a, b } do
                local col = place[p][1]
                local o = col[1][col[2] + step]
                if o and math.abs(o[2] - p[2]) > near and math.abs(o[2] - p[2]) <= far and (not y or math.abs(o[2] - p[2]) < math.abs(y - p[2])) then y = o[2] end
            end
            if y and b[1] - a[1] > near and b[1] - a[1] <= far then out[#out + 1] = { (a[1] + b[1]) / 2, (a[2] + y) / 2 } end
        end
    end end
    return Grid.apart(out, 2 * near)
end

function Grid.apart(dots, d)
    local out = {}
    for _i, p in ipairs(dots) do
        local free = true
        for _j, o in ipairs(out) do if (o[1] - p[1]) ^ 2 + (o[2] - p[2]) ^ 2 < d * d then free = false break end end
        if free then out[#out + 1] = p end
    end
    return out
end

function Grid.size() return math.max(1, math.ceil(0.087 * require("device").screen:getDPI() / 25.4)) end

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
    local band, floor = bit.band, math.floor
    local o, g = ffi.cast("int32_t *", out.data), ground and ffi.cast("int32_t *", ground.data)
    local os, gs = tonumber(out.stride) / 4, ground and tonumber(ground.stride) / 4
    local w, h = out.w, out.h
    local wide, high = out:getWidth(), out:getHeight()
    local ink = require("device").screen.night_mode and 0xFFFFFF or 0
    local plain -- the empty page as programs paint it (ui/sky.lua)
    if not ground then
        plain = require("apps/kos/ui/sky").turned(page) and 0 or 0xFFFFFF
        ink = 0xFFFFFF - plain
    end
    local seen = Grid.now.seen -- beside the part that is new the dots of before are still there
    for at in pairs(seen) do
        local x, y = at % w, floor(at / w)
        if x >= r.x and y >= r.y and x < r.x + r.w and y < r.y + r.h then seen[at] = nil end
    end
    local function bare(x, y)
        if x < 0 or y < 0 or x >= w or y >= h then return true end
        local c = o[y * os + x]
        local s = plain and bit.bor(band(c, 0xFF000000), plain) or g[y * gs + x]
        return c == s or seen[y * w + x] and c == bit.bor(band(s, 0xFF000000), ink)
    end
    local function same(now, before) -- a dot may lie there meanwhile
        return now == before or plain and band(before, 0xFFFFFF) == plain and band(now, 0xFFFFFF) == ink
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
    local side, clear = Grid.size(), Grid.inset() -- one inset stays empty between a dot and every letter, icon, line or edge (masih, 13:26)
    local around = {}
    for dy = -clear, clear do for dx = -clear, clear do if dx * dx + dy * dy <= clear * clear then around[#around + 1] = { dx, dy } end end end
    local dots = {}
    for who, list in pairs(groups) do for _i, p in ipairs(Grid.dots(list)) do
        local x, y = p[1], p[2]
        if map then x, y = map:toScreen(x, y) end
        if x and owner(x, y) == who then dots[#dots + 1] = { x, y, free = map } end
    end end
    for _id, k in pairs(kept) do
        local who, seen = nil, 0
        for _i, s in ipairs(k[2] or {}) do
            for g_, list in pairs(groups) do for _j, p in ipairs(list) do
                if math.abs(p[1] - s[1]) < 3 and math.abs(p[2] - s[2]) < 3 then who, seen = g_, seen + 1 end
            end end
        end
        if not k[2] or seen >= 2 then for _i, p in ipairs(k[1]) do if not who or owner(p[1], p[2]) == who then dots[#dots + 1] = { p[1], p[2], free = true } end end end
    end
    table.sort(dots, function(a, b) return a[2] < b[2] or a[2] == b[2] and a[1] < b[1] end)
    -- Only where a line of the grid goes on from one side of its window to the other: one that something interrupts is not told, so there
    -- are few guides (masih, 2026-12-31, 13:37).
    local whole = {}
    local function goes(who, x, y, lying)
        local key = who .. (lying and "v" or "u") .. (lying and y or x)
        if whole[key] == nil then
            local d, ok = rects[who] or { x = 0, y = 0, w = wide, h = high }, true
            local from, to = lying and d.x or d.y, lying and d.x + d.w or d.y + d.h
            for k = math.max(0, from) + 2, math.min(to, lying and wide or high) - 3 do
                if not bare(out:getPhysicalCoordinates(lying and k or x, lying and y or k)) then ok = false break end
            end
            whole[key] = ok
        end
        return whole[key]
    end
    local put = {}
    for _i, p in ipairs(dots) do -- first all are looked at, then painted
        local x, y = floor(p[1] - side / 2 + 0.5), floor(p[2] - side / 2 + 0.5)
        local free = x >= 0 and y >= 0 and x + side <= wide and y + side <= high
        for i = 1, #around do
            if not free then break end
            free = bare(out:getPhysicalCoordinates(x + floor(side / 2) + around[i][1], y + floor(side / 2) + around[i][2]))
        end
        if free and (p.free or goes(owner(x, y), x, y, true) or goes(owner(x, y), x, y, false)) then put[#put + 1] = { x, y } end
    end
    local rX, rY = r.x + r.w, r.y + r.h
    for _i, p in ipairs(Grid.apart(put, Quantum.rows(1) / 2)) do
        for dy = 0, side - 1 do for dx = 0, side - 1 do
            local px, py = out:getPhysicalCoordinates(p[1] + dx, p[2] + dy)
            if px >= r.x and py >= r.y and px < rX and py < rY then
                local at_ = py * os + px
                seen[py * w + px] = true
                o[at_] = bit.bor(band(plain and o[at_] or g[py * gs + px], 0xFF000000), ink)
            end
        end end
    end
end

return Grid
