-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Space of the keyboard, bent by hand: the keys go where space takes them.

masih, 2026-12-31: "Anywhere I must be able to warp space-time itself, so that the keys take the shape I like and fall in the right places";
no artificial limits, only those of the device; keys get smaller where space is tight, larger only under a lens. The mathematics is
Manifold.space (apps/kos/ui/manifold.lua): exact under the finger, never folds, no limit.

There is no switch. Two fingers on the keys are a lens as soon as one of them moves: its middle is between them, its width their distance, its
strength how far they open or close (masih, 13:07). One finger takes the keys along when it rested a moment (REST) before it moves;
While that finger rests after its pull, the stress around it goes: frame after frame the pull reaches further, as heat does, and so gets softer, until
it can't get softer or the finger is lifted. One that moves at once writes a word, one that hardly moves types, one that stays opens the other characters of its key. No key gets smaller
than its smallest readable letter: there the bend stops. Two fingers that go on closing make the whole keyboard smaller, letters and all, as
one page that is scaled (masih, 12:57); the same two fingers opened make it as large as it was before anything else gets larger.

    BendKeys.undo(bend), flat(bend)   takes the last pull back; all of them. BendKeys.change(what) does it to the keyboard on the screen
    BendKeys.place(keys, P, box)      pure: where each key stands and how large it is
    BendKeys.whole(z, a, b, least)    pure: how far the two fingers still bend, 0 … 1, and the size z of the whole keyboard after them
    BendKeys.softer(R, h, most)       pure: the reach of a pull one frame later, h = the size of a key
    BendKeys.stress(from, to, n)      pure: how much the key that is bent most is bent, from, to = the places of n keys as `points` gives them
    BendKeys.points(keys)             pure: the places of the flat page that `place` needs, nine for a key
    BendKeys.lay(keyboard, groups, o) the keyboard laid itself out flat; when its space is bent (or pulled just now) the keys are put there and the
                                      box of each group comes back, else nil
    BendKeys.dots(keys)               pure: where four keys meet; mark(keyboard, bb, x, y) paints them, on the flat keyboard too
    BendKeys.near(keyboard, ges)      a touch beside a small key belongs to the nearest one, as far as a fingertip reaches

A key is a point: its centre moves, it is never turned or deformed. Setting keyboard_bend: for each screen size and kind of keyboard the steps
of the pulls, plain numbers ({} = flat); keyboard_bend_reach: how far a pull reaches, in dp.
Tests: tools/corridor/bendkeys_test.lua, tools/windowTests/run.sh bend
]]

local Manifold = require("apps/kos/ui/manifold")

local BendKeys = {
    FINGER = 48, -- dp, 7.6 mm: what a fingertip covers
    TREMBLE = 8, -- dp: a finger that rests moves that much
    READ = 9,    -- dp, 1.4 mm: the lines of a letter are still told apart at 30 cm
    REACH = 90,  -- dp: before the person chose one
    REST = 0.25, -- s: longer than a finger waits before it writes a word, shorter than the long press
}

local floor, ceil, max, min, abs, sqrt = math.floor, math.ceil, math.max, math.min, math.abs, math.sqrt

---------------------------------------------------------------- pure

local AROUND = { { 0, 0 }, { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { -1, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 } } -- the centre, then pairs

function BendKeys.points(keys)
    local out = {}
    for _i, k in ipairs(keys) do
        for _j, a in ipairs(AROUND) do out[#out + 1] = { k.x + k.w / 2 * (1 + a[1]), k.y + k.h / 2 * (1 + a[2]) } end
    end
    return out
end

--- keys: { x, y, w, h } on the flat page; P: where space takes their points; box: { x, y, w, h } that no key leaves.
-- M: how much larger than on the flat page a key may be, under a lens; else 1. Returns { x, y, w, h, k } in whole pixels. Two keys that would touch both get smaller, so far that they don't.
function BendKeys.place(keys, P, box, M)
    local out, n = {}, #AROUND
    for i, k in ipairs(keys) do
        local at = (i - 1) * n
        local c, s = P[at + 1], M and M[i] or 1
        for j = 2, n, 2 do
            local a, b, d = P[at + j], P[at + j + 1], AROUND[j]
            s = min(s, sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) / sqrt((d[1] * k.w) ^ 2 + (d[2] * k.h) ^ 2))
        end
        s = min(s, 2 * min(c[1] - box.x, box.x + box.w - c[1]) / k.w, 2 * min(c[2] - box.y, box.y + box.h - c[2]) / k.h)
        out[i] = { cx = c[1], cy = c[2], k = max(0, s), w = k.w, h = k.h }
    end
    local least = {}
    for i = 1, #out do
        local a = out[i]
        for j = i + 1, #out do
            local b = out[j]
            local w, h = a.k * a.w + b.k * b.w, a.k * a.h + b.k * b.h
            local dx, dy = 2 * abs(a.cx - b.cx), 2 * abs(a.cy - b.cy)
            if dx < w and dy < h then
                local f = max(dx / w, dy / h)
                least[i], least[j] = min(least[i] or 1, f), min(least[j] or 1, f)
            end
        end
    end
    for i, a in ipairs(out) do
        local s = a.k * (least[i] or 1)
        local w, h = s * a.w / 2, s * a.h / 2
        local x, y = ceil(a.cx - w - 0.01), ceil(a.cy - h - 0.01)
        out[i] = { x = x, y = y, w = max(0, floor(a.cx + w + 0.01) - x), h = max(0, floor(a.cy + h + 0.01) - y), k = s }
    end
    return out
end

--- Where four keys meet: { { x, y }, … }, one place for two neighbours in a row and the two below them. Where the rows are shifted against
-- each other it lies in the middle between the two joints.
function BendKeys.dots(keys)
    local rows, list, out = {}, {}, {}
    for _i, k in ipairs(keys) do
        if not rows[k.y] then rows[k.y] = {} list[#list + 1] = k.y end
        table.insert(rows[k.y], k)
    end
    table.sort(list)
    local function joints(row)
        table.sort(row, function(a, b) return a.x < b.x end)
        local at = {}
        for i = 2, #row do
            local a, b = row[i - 1], row[i]
            if b.x - a.x - a.w <= min(a.w, b.w) / 4 then at[#at + 1] = { (a.x + a.w + b.x) / 2, min(a.w, b.w) / 2 } end
        end
        return at
    end
    for i = 2, #list do
        local up, down = rows[list[i - 1]], rows[list[i]]
        local bottom = up[1].y + up[1].h
        if down[1].y - bottom <= up[1].h / 4 then
            local under, taken = joints(down), {}
            for _j, u in ipairs(joints(up)) do
                local best, least
                for n, d in ipairs(under) do
                    local far = abs(d[1] - u[1])
                    if not taken[n] and far <= min(u[2], d[2]) + 1 and (not least or far < least) then best, least = n, far end
                end
                if best then
                    taken[best] = true
                    out[#out + 1] = { (u[1] + under[best][1]) / 2, (bottom + down[1].y) / 2 }
                end
            end
        end
    end
    return out
end

--- The key nearest to x, y whose edge is at most `far` away; nil when x, y lies on a key.
function BendKeys.nearest(rects, x, y, far)
    local best, least
    for i, r in ipairs(rects) do
        local dx, dy = max(r.x - x, 0, x - r.x - r.w), max(r.y - y, 0, y - r.y - r.h)
        local d = sqrt(dx * dx + dy * dy)
        if r.w > 0 and r.h > 0 and d <= far and (not least or d < least) then best, least = i, d end
    end
    return best, least
end

--- The whole keyboard has the size z; two fingers go from the distance a to b. bends: how far of that way space could follow, 0 … 1, or
-- nil before that is known. Returns how far of the way bends space, and the new size; never smaller than `least`.
function BendKeys.whole(z, a, b, least, bends)
    if a <= 0 then return 1, z end
    if z < 1 and b > a then -- first as large as it was
        if z * b <= a then return 0, z * b / a end
        return (z * b / a - 1) / (b / a - 1), 1
    end
    if z < 1 then bends = 0 end -- it bent as far as it could already
    if not bends then return 1, z end
    local d = a + (b - a) * bends -- so far apart were they when space could not go on
    return bends, max(min(least, z), min(1, z * b / d))
end

--- One frame of rest: every key goes to the mean of its four neighbours, h away. A bell curve stays one and its variance grows by h^2 / 2.
function BendKeys.softer(R, h, most) return min(max(R, most), sqrt(R * R + h * h / 2)) end

function BendKeys.stress(from, to, n)
    local most, m = 0, #AROUND
    for i = 0, n - 1 do
        local c, d = from[i * m + 1], to[i * m + 1]
        for j = 2, m do
            local p, q = from[i * m + j], to[i * m + j]
            local u, v = p[1] - c[1], p[2] - c[2]
            most = max(most, ((q[1] - d[1] - u) ^ 2 + (q[2] - d[2] - v) ^ 2) / max(1, u * u + v * v))
        end
    end
    return sqrt(most)
end

---------------------------------------------------------------- what is kept

local function dp(n) return n * require("device").screen:getDPI() / 160 end
local function UI() return require("ui/uimanager") end

local function all() return G_reader_settings:readSetting("keyboard_bend") or {} end

local function keep(id, bend)
    local list = all()
    list[id] = bend and (#bend.pulls > 0 or bend.old) and { steps = bend.steps, pulls = bend.pulls, old = bend.old, top = bend.top, at = bend.at, size = bend.size, sizes = bend.sizes } or nil
    G_reader_settings:saveSetting("keyboard_bend", list)
end

function BendKeys.reach() return G_reader_settings:readSetting("keyboard_bend_reach") or BendKeys.REACH end

--- Takes the last pull back; after "flat" the whole shape.
function BendKeys.undo(bend)
    local n = table.remove(bend.pulls)
    if n then
        for _i = 1, n do table.remove(bend.steps) end
        local sizes, i = bend.sizes or {}, #bend.pulls + 1
        if sizes[i] then bend.size, sizes[i] = sizes[i], nil end
    elseif bend.old then
        bend.steps, bend.pulls, bend.size, bend.sizes, bend.old = bend.old.steps, bend.old.pulls, bend.old.size, bend.old.sizes, nil
    end
end

function BendKeys.flat(bend)
    if #bend.pulls == 0 then return end
    bend.old = { steps = bend.steps, pulls = bend.pulls, size = bend.size, sizes = bend.sizes }
    bend.steps, bend.pulls, bend.size, bend.sizes = {}, {}, nil, nil
end

---------------------------------------------------------------- the keyboard

local places, changes = {}, 0 -- where the points of a layout went: Shift and the other pages come back to it without counting again

--- The keys of a group of rows and the strip above them, with their places on the screen; x, y, w, h = the room it stands in the middle of.
function BendKeys.rows(group, x, y, w, h)
    local size, keys, strip = group:getSize(), {}, nil
    x, y = x + floor((w - size.w) / 2), y + floor((h - size.h) / 2)
    for i, row in ipairs(group) do
        local wide, o = row:getSize().w, group._offsets[i]
        local left = x + (group.align == "center" and floor((size.w - wide) / 2) or group.align == "right" and size.w - wide or 0)
        for j, k in ipairs(row) do
            if k.row_idx and row._offsets then
                keys[#keys + 1] = { vk = k, x = left + row._offsets[j].x, y = y + o.y, w = k.width, h = k.height }
            elseif i == 1 and not k.row_idx then -- also a row of its own: the grip, the stick and the button over the right half
                strip = { widget = row, x = left, w = wide }
            end
        end
    end
    if strip and keys[1] then strip.h = keys[1].y - y end
    return keys, strip
end

-- Every point of the flat keyboard to where space takes it; map(x, y) of a group that was moved since is moved with it
local function through(b, from, map)
    local out = {}
    for i, p in ipairs(from) do
        local g = b.groups[b.whose[i]]
        local x, y = map(p[1] - g.dx, p[2] - g.dy)
        out[i] = { x + g.dx, y + g.dy }
    end
    return out
end

-- How much larger each key may be by these steps, times what it was
local function larger(b, from, was, space, steps)
    local out = {}
    for i, k in ipairs(b.keys) do
        local g, p = b.groups[k.g], from[(i - 1) * #AROUND + 1]
        out[i] = (was and was[i] or 1) * space:enlarged(steps, p[1] - g.dx, p[2] - g.dy)
    end
    return out
end

local function union(a, x, y, w, h)
    if not a then return { x = x, y = y, w = w, h = h } end
    local x1, y1 = max(a.x + a.w, x + w), max(a.y + a.h, y + h)
    a.x, a.y = min(a.x, x), min(a.y, y)
    a.w, a.h = x1 - a.x, y1 - a.y
    return a
end

local function smaller(b, z) -- the whole keyboard around the middle of its bottom edge, each half around its own
    for i, r in ipairs(b.rects) do
        local g = b.groups[b.keys[i].g]
        local cx, cy = g.x + g.w / 2, g.y + g.h
        local x, y = ceil(cx + (r.x - cx) * z - 0.01), ceil(cy + (r.y - cy) * z - 0.01)
        b.rects[i] = { x = x, y = y, w = max(0, floor(cx + (r.x + r.w - cx) * z + 0.01) - x), h = max(0, floor(cy + (r.y + r.h - cy) * z + 0.01) - y), k = r.k * z }
    end
    b.seen = {}
    for i, p in ipairs(b.now) do
        local g = b.groups[b.whose[i]]
        local cx, cy = g.x + g.w / 2, g.y + g.h
        b.seen[i] = { cx + (p[1] - cx) * z, cy + (p[2] - cy) * z }
    end
end

local function stand(b, P, M, z)
    local kb = b.keyboard
    b.now, b.large, b.rects = P, M, BendKeys.place(b.keys, P, b.bounds, M)
    b.size, b.seen = z or 1, P
    if b.size < 1 then smaller(b, b.size) end
    local label = kb.label_size or kb.scaled_label_size
    for i, k in ipairs(b.keys) do
        local r, vk = b.rects[i], k.vk
        vk.full_w, vk.full_h = k.w, k.h -- a popup of it is as large as on the flat page
        local size = label
        if label then -- the letter gets smaller with its key, but not smaller than one can read
            k.letter = k.letter or vk.face.size / label
            size = max(1, floor(label * r.k + 0.5), min(label, ceil(dp(BendKeys.READ) * b.size / k.letter)))
        end
        if vk.width ~= r.w or vk.height ~= r.h then
            vk.width, vk.height, vk.label_size = r.w, r.h, size
            vk:look()
        end
    end
    for g, group in ipairs(b.groups) do
        local box, s, top = nil, group.strip, math.huge
        for i, k in ipairs(b.keys) do
            local r = b.rects[i]
            if k.g == g then box = union(box, r.x, r.y, r.w, r.h) end
            if s and (k.g == g or r.x < s.x + s.w and s.x < r.x + r.w) then top = min(top, r.y) end
        end
        if s then
            s.y = top - s.h
            box = union(box, s.x, s.y, s.w, s.h)
        end
        group.box = box or { x = group.x, y = group.y, w = group.w, h = group.h }
    end
end

local function ground(b, bb) -- what is seen without the keyboard
    if b.ground then b.ground:free() end
    if b.docked then b.ground = bb:copy() return end -- it has a strip of its own, above it nothing of it is seen
    b.ground = require("ffi/blitbuffer").new(bb:getWidth(), bb:getHeight(), bb:getType())
    b.ground:setInverse(bb:getInverse())
    local stack, last = UI()._window_stack, 0
    for i = 1, #stack do if stack[i].widget == b.keyboard then last = i - 1 end end
    local base = last
    while base > 1 and not stack[base].widget.covers_fullscreen do base = base - 1 end
    for i = max(1, base), last do stack[i].widget:paintTo(b.ground, stack[i].x, stack[i].y) end
end

--- While space is pulled only the keyboard is painted: what it uncovers comes from a copy.
function BendKeys.under(keyboard, bb)
    local b = keyboard.bent
    if not (b and b.pulling) then return end
    if not b.ground then ground(b, bb) end
    bb:blitFrom(b.ground, 0, 0, 0, 0, bb:getWidth(), bb:getHeight())
end

function BendKeys.pulling(keyboard) return keyboard.bent and keyboard.bent.pulling end

--- Nothing but a dot where four keys meet, no border and no line (masih, 2026-12-31): the fewest pixels that still tell how space lies.
-- One that comes too near to another one or to a letter is not seen. near: only those at this rectangle.
function BendKeys.mark(keyboard, bb, x, y, near)
    local m = keyboard.marks
    if not m then return end
    local Grid = require("apps/kos/ui/grid")
    local s, clear, b = Grid.size(), Grid.inset(), keyboard.bent -- the padding round a dot is that of the grid
    local at = b and b.seen or m.at
    if m.seen_of ~= at then
        m.seen_of, m.seen = at, {}
        local gap, put = dp(BendKeys.READ), {}
        for i = m.first, m.last do
            local p, free = at[i], true
            local n = 0
            for _g, g in ipairs(m.groups) do for _k, k in ipairs(g.keys) do
                n = n + 1
                local r, letter = b and b.rects[n] or k, k.vk.face.size / 2 + clear
                if abs(r.x + r.w / 2 - p[1]) < letter and abs(r.y + r.h / 2 - p[2]) < letter then free = false end
            end end
            for _j, o in ipairs(put) do free = free and (o[1] - p[1]) ^ 2 + (o[2] - p[2]) ^ 2 >= gap * gap end
            if free then put[#put + 1] = p m.seen[i] = true end
        end
    end
    if m.docked then y = y + keyboard[1].dimen.h - m.docked end
    for i = m.first, m.last do
        local p, g = at[i], m.groups[m.whose[i]]
        local now = g.now and g.now()
        local px, py = floor(x + p[1] + (now and now.x - g.x or 0) - s / 2 + 0.5), floor(y + p[2] + (now and now.y - g.y or 0) - s / 2 + 0.5)
        if m.seen[i] and (not near or px + s >= near.x and py + s >= near.y and px <= near.x + near.w and py <= near.y + near.h) then
            bb:paintRect(px, py, s, s, require("ffi/blitbuffer").COLOR_BLACK)
        end
    end
end

local function paint(b, bb, x, y)
    local kb = b.keyboard
    if b.pulling and not kb.glass then BendKeys.under(kb, bb) end -- with glass it was done before the blur (apps/kos/keyblur.lua)
    if b.docked then
        y = y + kb[1].dimen.h - b.bottom
        bb:paintRect(x, y + b.top, b.width, b.bottom - b.top, kb:_paper())
    elseif not kb.glass then -- the paper under the keys has their shape
        for _i, a in ipairs(BendKeys.spans(kb)) do
            local from = 0
            for row = 1, a.h do
                local x0, x1 = a.spans[2 * from], a.spans[2 * from + 1]
                if row == a.h or a.spans[2 * row] ~= x0 or a.spans[2 * row + 1] ~= x1 then
                    bb:paintRect(x + a.x + x0, y + a.y + from, x1 - x0, row - from, kb:_paper())
                    from = row
                end
            end
        end
    end
    for _g, g in ipairs(b.groups) do
        local ox, oy = x, y
        local now = g.now and g.now() -- a half that is being dragged, a keyboard that floats
        if now then ox, oy = x + now.x - g.x, y + now.y - g.y end
        g.ox, g.oy = ox, oy
        local s = g.strip
        if s then
            s.widget:paintTo(bb, ox + s.x, oy + s.y)
        end
    end
    for i, k in ipairs(b.keys) do
        local r, g = b.rects[i], b.groups[k.g]
        k.vk:paintTo(bb, g.ox + r.x, g.oy + r.y)
    end
    if b.stick then
        kb:_paintStick(bb, x, y)
    end
end

function BendKeys.id() -- a shape belongs to a size of the screen and a kind of keyboard
    local KbdPlace, sw, sh = require("apps/kos/kbdplace"), require("ui/dock").size()
    if KbdPlace.slot then return ("%dx%d slot"):format(KbdPlace.slot.w, KbdPlace.slot.h) end
    return ("%dx%d %s"):format(sw, sh, KbdPlace.mode())
end

--- groups: { { x, y, w, h = the flat place, keys = {…}, strip = {…} or nil, now = function or nil }, … }
-- o: kind = "docked", "split", …; docked = in a strip at the bottom; moves = its place was chosen: the shape goes with it; slot; stick.
function BendKeys.lay(keyboard, groups, o)
    local sw, sh = require("ui/dock").size()
    local id = BendKeys.id()
    local bend = all()[id] or { steps = {}, pulls = {} }
    local bar = require("apps/kos/kbdplace").barHeight()
    local whose, marks = {}, {}
    keyboard.bent, keyboard.marks = nil, nil
    if keyboard:_paper() == require("ffi/blitbuffer").COLOR_WHITE then
        for i, g in ipairs(groups) do for _j, p in ipairs(BendKeys.dots(g.keys)) do marks[#marks + 1], whose[#whose + 1] = p, i end end
        keyboard.marks = { groups = groups, at = marks, whose = whose, first = 1, last = #marks, docked = o.docked and sh - bar }
    end
    keyboard.key_groups = groups
    if BendKeys.pulled ~= keyboard and #bend.pulls == 0 then return nil end
    local top, flat_top, bottom = 0, math.huge, sh - bar -- halves stand low where nobody asked for the bar's room
    local b = { id = id, bend = bend, keyboard = keyboard, groups = groups, docked = o.docked, stick = o.stick, keys = {}, whose = {},
        width = sw, bottom = sh - bar }
    for i, g in ipairs(groups) do
        for _i, k in ipairs(g.keys) do
            k.g, b.keys[#b.keys + 1] = i, k
            flat_top, bottom = min(flat_top, k.y), max(bottom, k.y + k.h)
        end
        if g.strip then top = max(top, g.strip.h) end
    end
    if #b.keys == 0 then return nil end
    if o.docked then top = top + 2 * dp(BendKeys.FINGER) end -- the page above it keeps the room of its bar and of one more touch
    top = floor(min(max(top, o.kind == "reach" and require("apps/kos/ui/quantum").rows(1) or 0), flat_top))
    b.bounds = o.slot and { x = o.slot.x, y = min(o.slot.y + top, flat_top), w = o.slot.w, h = o.slot.y + o.slot.h - min(o.slot.y + top, flat_top) }
        or { x = 0, y = top, w = sw, h = bottom - top }
    if #bend.steps == 0 and not bend.old then bend.at = nil end
    if o.moves then
        bend.at = bend.at or {}
        for i, g in ipairs(groups) do bend.at[i] = bend.at[i] or { g.x, g.y } end
    end
    if bend.top and bend.top ~= b.bounds.y then -- the strip above the keys has another height now, the keys keep their places
        for _i, list in ipairs{ bend.steps, bend.old and bend.old.steps or {} } do for _j, s in ipairs(list) do
            for i = 3, #s, 4 do s[i] = s[i] + bend.top - b.bounds.y end
        end end
    end
    bend.top = b.bounds.y
    local flat, name = BendKeys.points(b.keys), { id, changes }
    for i in ipairs(flat) do b.whose[i] = b.keys[floor((i - 1) / #AROUND) + 1].g end
    for i, k in ipairs(b.keys) do name[#name + 1] = k.x .. "," .. k.y .. "," .. k.w end
    for i, g in ipairs(groups) do
        local at = o.moves and bend.at[i] or { g.x, g.y }
        g.dx, g.dy = g.x - at[1], g.y - at[2]
        name[#name + 1] = g.dx .. ":" .. g.dy
    end
    if keyboard.marks then -- the dots go with space too
        keyboard.marks.first, keyboard.marks.last = #flat + 1, #flat + #marks
        for i, p in ipairs(marks) do flat[#flat + 1], b.whose[#flat + 1] = p, whose[i] end
        keyboard.marks.whose = b.whose
    end
    b.name = table.concat(name, " ", 3)
    if places.changes ~= changes then places = { changes = changes } end
    local key = id .. b.name
    local space = Manifold.space(b.bounds, bend.steps)
    places[key] = places[key] or { through(b, flat, function(x, y) return space:toScreen(x, y) end), larger(b, flat, nil, space, bend.steps) }
    b.key, b.base, b.base_large = key, places[key][1], places[key][2]
    stand(b, b.base, b.base_large, bend.size)
    b.top = b.groups[1].box.y
    for _i, g in ipairs(groups) do b.top = min(b.top, g.box.y) end
    keyboard.bent = b
    local WidgetContainer, Geom = require("ui/widget/container/widgetcontainer"), require("ui/geometry")
    keyboard[1] = WidgetContainer:new{ dimen = Geom:new{ w = sw, h = b.bottom } }
    for _i, g in ipairs(groups) do if g.strip then table.insert(keyboard[1], g.strip.widget) end end
    for _i, k in ipairs(b.keys) do table.insert(keyboard[1], k.vk) end
    keyboard[1].paintTo = function(_, bb, x, y) paint(b, bb, x, y) end
    if o.docked then groups[1].box = { x = 0, y = b.top, w = sw, h = b.bottom - b.top } end
    local boxes = {}
    for i, g in ipairs(groups) do boxes[i] = g.box end
    return boxes
end

--- For the blur behind the keys: the rectangles, each with the part of every row that lies between its first and its last key.
function BendKeys.spans(keyboard)
    local b, out = keyboard.bent, {}
    for i, g in ipairs(b.groups) do
        local box = g.box
        local x, y, w, h = floor(box.x), floor(box.y), ceil(box.w), ceil(box.h)
        local from, to = {}, {}
        local function add(r)
            for row = max(0, floor(r.y) - y), min(h, floor(r.y + r.h) - y) - 1 do
                from[row], to[row] = min(from[row] or w, r.x - x), max(to[row] or 0, r.x + r.w - x)
            end
        end
        if g.strip then add(g.strip) end
        for j, k in ipairs(b.keys) do if k.g == i then add(b.rects[j]) end end
        local spans, a, z = require("ffi").new("int32_t[?]", 2 * h), 0, 0
        for row = 0, h - 1 do -- between two rows of keys as in the one above
            a, z = from[row] or a, to[row] or z
            spans[2 * row], spans[2 * row + 1] = max(0, a), min(w, z)
        end
        local ox, oy = 0, 0
        local now = g.now and g.now()
        if now then ox, oy = now.x - g.x, now.y - g.y end
        out[i] = { x = x + ox, y = y + oy, w = w, h = h, spans = spans }
    end
    return out
end

--- A touch beside a key that got small belongs to the nearest key, as far as a fingertip reaches. Returns the touch as that key gets it.
function BendKeys.near(keyboard, ges)
    local kind, p = ges.ges, ges.pos
    if not p or kind ~= "tap" and kind ~= "hold" and kind ~= "hold_release" and kind ~= "double_tap" then return ges end
    local rects = {}
    for i, k in ipairs(keyboard.bent.keys) do rects[i] = k.vk.dimen and k.vk.dimen.x and k.vk.dimen or { x = 0, y = 0, w = 0, h = 0 } end
    for _i, g in ipairs(keyboard.bent.groups) do
        local d = g.strip and g.strip.widget.dimen
        if d and d.x and p.x >= d.x and p.x < d.x + d.w and p.y >= d.y and p.y < d.y + d.h then return ges end
    end
    local i, far = BendKeys.nearest(rects, p.x, p.y, dp(BendKeys.FINGER) / 2)
    if not i or far == 0 then return ges end
    local r = rects[i]
    return setmetatable({ pos = require("ui/geometry"):new{ x = floor(r.x + r.w / 2), y = floor(r.y + r.h / 2), w = 0, h = 0 } }, { __index = ges })
end

---------------------------------------------------------------- pulling

local down, order, mine = {}, {}, nil -- the fingers that began on the keys, the first one first; mine: they bend space now

--- Undo or flat for the keyboard on the screen.
function BendKeys.change(what)
    local id, keyboard = BendKeys.id(), require("apps/kos/kbdplace").keyboard
    local bend = all()[id]
    if not bend then return end
    what(bend)
    changes = changes + 1
    keep(id, bend)
    if keyboard and keyboard.visible then
        keyboard:initLayer(keyboard.keyboard_layer)
        UI():setDirty("all", "ui")
    end
end

--- Is there something to undo?
function BendKeys.shaped() return all()[BendKeys.id()] ~= nil end

local function held(b) -- the places of up to two fingers, in the space of the group each began in
    local from, to = {}, {}
    for i = 1, min(2, #order) do
        local f = down[order[i]]
        if not f.g then
            local _k, least
            for j, r in ipairs(b.rects) do
                local d = (r.x + r.w / 2 - f.from[1]) ^ 2 + (r.y + r.h / 2 - f.from[2]) ^ 2
                if not least or d < least then least, f.g = d, b.keys[j].g end
            end
        end
        local g = b.groups[f.g]
        local cx, cy, z = g.x + g.w / 2, g.y + g.h, b.bend.size or 1 -- in the keyboard as large as it is flat
        local function real(p) return { cx + (p[1] - cx) / z - g.dx, cy + (p[2] - cy) / z - g.dy } end
        from[i], to[i] = real(f.from), real(f.at)
    end
    return from, to
end

-- What was pulled with these fingers stays; the next ones go on from there
local function settle(b)
    b.bend.size = b.size < 1 and b.size or nil
    if b.new then
        for _i, s in ipairs(b.new) do b.bend.steps[#b.bend.steps + 1] = s end
        b.count, b.base, b.base_large, b.new = b.count + #b.new, b.now, b.large, nil
    end
    b.reach = nil -- the next pull begins as tight as every one
    for _s, f in pairs(down) do f.from = f.at end
end

local function readable(b, P, M) -- is every key still as large as its smallest letter?
    for i, r in ipairs(BendKeys.place(b.keys, P, b.bounds, M)) do
        local side = min(b.keys[i].w, b.keys[i].h)
        if r.k * side < min(side, dp(BendKeys.READ)) then return false end
    end
    return true
end

local due -- when the next frame is counted: "now" or "rest"
local frame
local function rest() frame(true) end

frame = function(resting) -- resting: no finger moved since the last one
    local start = require("ui/time").now()
    if due == "rest" and not resting then UI():unschedule(rest) end
    due = nil
    local kb = require("apps/kos/kbdplace").keyboard
    local b = kb and kb.bent
    if not (b and b.pulling and mine) then return end
    -- always from where the fingers began to where they are: the way between leaves no trace, and back at the beginning space is as it was
    local from, to = held(b)
    local space, R = Manifold.space(b.bounds, {}), b.reach or dp(BendKeys.reach())
    local wide = R
    if resting then
        R = BendKeys.softer(R, min(b.keys[1].w, b.keys[1].h), max(b.bounds.w, b.bounds.h))
        if R <= wide then return end
    end
    local function try(t)
        local part = {}
        for i, p in ipairs(to) do part[i] = { from[i][1] + (p[1] - from[i][1]) * t, from[i][2] + (p[2] - from[i][2]) * t } end
        space.steps = {}
        local new = part[2] and space:lens(from, part) or space:pull(from, part, R)
        return new, through(b, b.base, function(x, y) return space:move(new, x, y) end), larger(b, b.base, b.base_large, space, new)
    end
    local z, most, apart, now, least = b.bend.size or 1, 1, nil, nil, nil
    if from[2] then
        local function far(p) return sqrt((p[1][1] - p[2][1]) ^ 2 + (p[1][2] - p[2][2]) ^ 2) end
        local wide = math.huge
        for _i, g in ipairs(b.groups) do wide = min(wide, g.w) end
        apart, now, least = far(from), far(to), min(1, 2 * dp(BendKeys.FINGER) / wide) -- two fingertips still fit on it: it can be opened again
        most, z = BendKeys.whole(z, apart, now, least)
    end
    local new, P, M
    if most > 0 then new, P, M = try(most) else new, P, M = {}, b.base, b.base_large end
    if resting then
        -- as soft as it gets: between the finger and the edges, which stay, it would only tighten again. Nothing is counted or painted any more
        if BendKeys.stress(b.base, P, #b.keys) >= BendKeys.stress(b.base, b.now, #b.keys) or not readable(b, P, M) then return end
        b.reach = R
    elseif most > 0 and not readable(b, P, M) then
        local lo, hi = 0, most
        new, P, M = {}, b.base, b.base_large
        for _i = 1, 6 do
            local t = (lo + hi) / 2
            local n, p, m = try(t)
            if readable(b, p, m) then lo, new, P, M = t, n, p, m else hi = t end
        end
        if apart and now < apart then most, z = BendKeys.whole(z, apart, now, least, lo) end
    end
    b.new = new
    local was, new_picture = b.rects, not resting
    stand(b, P, M, z)
    for i, o in ipairs(was) do
        local n = b.rects[i]
        new_picture = new_picture or n.x ~= o.x or n.y ~= o.y or n.w ~= o.w or n.h ~= o.h
    end
    if new_picture then UI():setDirty(kb, "fast") end -- less than a pixel: nothing to paint
    if #order == 1 and #new > 0 and not require("device"):hasEinkScreen() then
        due = "rest"
        local work = require("ui/time")
        UI():nextTick(function() -- it was painted: now the time that it took is known
            if due == "rest" and mine then UI():scheduleIn(require("apps/kos/ui/pictures").pause(work.to_s(work.now() - start)), rest) end
        end)
    end
end
function BendKeys.frame() frame() end
BendKeys.rest = rest

local function inside(r, x, y) return r and r.x and x >= r.x and y >= r.y and x < r.x + r.w and y < r.y + r.h end

-- Is x, y on the keys, not on the strip above them, and nothing over them?
local function onKeys(kb, x, y)
    local on = false
    for _i, g in ipairs(kb.key_groups or {}) do
        if g.strip and inside(g.strip.widget.dimen, x, y) then return false end
        on = on or kb.bent and not kb.glass and inside(g.box, x, y)
        for _j, k in ipairs(g.keys) do on = on or inside(k.vk.dimen, x, y) end
    end
    if not on and kb.bent and kb.glass then on = BendKeys.nearest(kb.bent.rects, x, y, dp(BendKeys.FINGER) / 2) ~= nil end -- as far as a fingertip reaches
    if not on then return false end
    local stack = UI()._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w == kb then return true end
        if not w.toast and not w.invisible and (w.modal or inside(w.dimen, x, y)) then return false end
    end
    return false
end

local function begin(kb)
    for _i, s in ipairs(order) do if not onKeys(kb, down[s].from[1], down[s].from[2]) then return false end end
    if not kb.bent then
        BendKeys.pulled = kb -- the same picture, laid out so that it can move
        kb:initLayer(kb.keyboard_layer)
        BendKeys.pulled = nil
    end
    if not kb.bent then return false end
    kb._sw_path = nil
    mine, kb.bent.pulling, kb.bent.count, kb.bent.before = true, true, 0, { size = kb.bent.bend.size, top = kb.bent.top }
    return true
end

local function finish(kb)
    local b = kb.bent
    if due == "now" then frame() end
    settle(b)
    if due == "rest" then UI():unschedule(rest) end
    due, b.pulling, mine = nil, nil, nil
    if b.ground then b.ground:free() b.ground = nil end
    if b.count > 0 or b.bend.size ~= b.before.size then
        b.bend.pulls[#b.bend.pulls + 1], b.bend.old = b.count, nil
        if b.bend.size ~= b.before.size then
            b.bend.sizes = b.bend.sizes or {}
            b.bend.sizes[#b.bend.pulls] = b.before.size or 1
        end
        changes = changes + 1
        places = { changes = changes, [b.key] = { b.base, b.base_large } }
        keep(b.id, b.bend)
    end
    kb:initLayer(kb.keyboard_layer)
    -- The picture is there already: it is painted once more for what the strip above the keys offers now, the page only where it gets other room
    local same = not kb.glass and kb.bent and (not b.docked or kb.bent.top == b.before.top)
    UI():setDirty(same and kb or "all", "ui")
end

--- Takes one frame of touches, { { slot, id (-1 = lifted), x, y }, … }, at the time `now` in seconds. True: nobody else gets it; the second
-- value is true when the fingers were taken over just now.
function BendKeys.touch(kb, tevs, now)
    local was, bends = mine, false
    local far = dp(BendKeys.TREMBLE)
    for _i, t in ipairs(tevs) do
        local f = down[t.slot]
        if t.id == -1 then
            if f then
                if mine and kb.bent then
                    if #order == 1 then finish(kb)
                    else
                        if due == "now" then frame() end
                        settle(kb.bent)
                    end
                end
                down[t.slot] = nil
                for i, s in ipairs(order) do if s == t.slot then table.remove(order, i) break end end
            end
        elseif t.x and t.y then
            if not f then
                if mine and kb.bent then
                    if due == "now" then frame() end
                    settle(kb.bent)
                end
                local first = down[order[1]]
                order[#order + 1] = t.slot
                down[t.slot] = { from = { t.x, t.y }, at = { t.x, t.y }, since = now, late = first and first.moved }
            else
                f.at = { t.x, t.y }
                if not mine and not f.moved and (t.x - f.from[1]) ^ 2 + (t.y - f.from[2]) ^ 2 >= far * far then
                    f.moved = true
                    bends = #order == 1 and now - f.since >= BendKeys.REST
                    if #order >= 2 then -- both were still when the second one came
                        bends = not down[order[2]].late
                    end
                end
            end
        end
    end
    if bends and not mine then begin(kb) end
    if mine and due ~= "now" then
        if due == "rest" then UI():unschedule(rest) end
        due = "now"
        UI():nextTick(BendKeys.frame)
    end
    return (mine or was) and true or false, mine and not was
end

function BendKeys.install()
    local detector = require("device").input.gesture_detector
    if not detector or detector._kos_bend then return end
    detector._kos_bend = true
    local feedEvent, time = detector.feedEvent, require("ui/time")
    detector.feedEvent = function(self, tevs)
        local kb = require("apps/kos/kbdplace").keyboard
        if kb and kb.visible and (kb.key_groups or #order > 0) then
            local list = {}
            for i, t in ipairs(tevs) do
                local pos = t.x and t.y and self:adjustGesCoordinate{ ges = "tap", pos = require("ui/geometry"):new{ x = t.x, y = t.y, w = 0, h = 0 } }.pos
                list[i] = { slot = t.slot or 0, id = t.id, x = pos and pos.x, y = pos and pos.y }
            end
            local ok, kept, first = pcall(BendKeys.touch, kb, list, time.to_s(time.monotonic()))
            if not ok then
                require("logger").err("BendKeys:", kept)
                down, order, mine = {}, {}, nil
            elseif kept then
                if first then self:dropContacts() end
                return {}
            end
        elseif #order > 0 then down, order, mine = {}, {}, nil end
        return feedEvent(self, tevs)
    end
end

return BendKeys
