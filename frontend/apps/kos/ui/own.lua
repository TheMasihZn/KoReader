-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Each window paints only itself (functions/ownUpdates.function).

masih, 2027-01-01: no window is ever updated because another one was. KOReader paints everything that lies over a changed window again, and a
workspace painted all its windows; a simulation beside Holy Cart painted Holy Cart sixty times a second.

Here a changed window is painted on a page of its own, and only the places where it can be seen are copied to the screen. What lies over it
is asked once for its shape: it is painted on black and on white, and where both are the same nothing shines through. The shape is kept
until something over the window moves, changes its size or says that it has changed.

    Own.able(window)                    can it be painted alone? Not when it is see-through, being moved, or a blueprint
    Own.paint(window, part, paint)      paints a part (Geom, on the screen) with paint(bb) and shows it: at once, or with the next picture when the
                                        shape isn't known yet. false: it can't be done, paint the window the usual way
    Own.covered(window)                 is nothing of it seen, as far as that is known without painting?
    Own.changed(widget, region)         UIManager:setDirty says so: the kept shapes may be wrong
    Own.before(um), Own.pass(um, …)     UIManager:_repaint: takes out what is painted alone; paints it

`window` is a pane of a workspace or a window of UIManager. UIManager._dirty holds what is waiting, so each corridor has its own. A window of
UIManager is painted alone when it says `paints_alone = true`.
]]

local BB = require("ffi/blitbuffer")
local Geom = require("ui/geometry")
local ffi = require("ffi")
local Screen = require("device").screen

local Own = {}
local UIManager -- it loads this file

local covers = setmetatable({}, { __mode = "k" }) -- the kept shape over a window
local pages, depth = {}, 0 -- what is painted alone is painted here first. A window can hold a whole UniOS that paints itself meanwhile: each depth has its own
local quiet = false

local function ui() UIManager = UIManager or require("ui/uimanager") return UIManager end

local function Kept() return require("apps/kos/ui/kept") end

local function workspace(w) return rawget(w, "workspace") or nil end

local BYTES = { [BB.TYPE_BB8] = 1, [BB.TYPE_BBRGB32] = 4 }

local function inside(r)
    local x, y = math.max(0, r.x), math.max(0, r.y)
    return Geom:new{ x = x, y = y, w = math.max(0, math.min(Screen.bb:getWidth(), r.x + r.w) - x), h = math.max(0, math.min(Screen.bb:getHeight(), r.y + r.h) - y) }
end

local function roomOf(w) return inside(workspace(w) and w.rect or { x = 0, y = 0, w = Screen.bb:getWidth(), h = Screen.bb:getHeight() }) end

--- Does an open keyboard show there what lies below it, blurred, bent or small? Then it has to be painted after it.
local function mirrored(r)
    local Place = package.loaded["apps/kos/kbdplace"]
    local k = Place and Place.keyboard
    if not k or not k.visible then return false end
    local Lens = package.loaded["apps/kos/lensview"]
    local map = Lens and Lens.map
    if map and r:intersectWith(Geom:new{ x = map.source.x, y = map.source.y, w = map.source.w, h = map.source.h }) then return true end
    if not (k.glass or k.bent or map) then return false end
    for _i, part in ipairs(require("apps/kos/keyblur").rects(k)) do if r:intersectWith(Geom:new{ x = part.x, y = part.y, w = part.w, h = part.h }) then return true end end
    return false
end

--- Where a window of UIManager paints, or nil when it doesn't say so: many only know their size and stand at 0, 0.
local function placeOf(o)
    local d = o.is_keyboard and o.placement_rect or o.dimen
    if not (d and d.w and d.h) or not o.is_keyboard and (d.x or 0) == 0 and (d.y or 0) == 0 then return nil end
    return Geom:new{ x = d.x, y = d.y, w = d.w, h = d.h }
end

--- A question puts everything behind it in the shade (apps/kos/ui/motion.lua). What is painted there alone becomes as dark.
local function shade(dark, x, y, w, h) if dark then require("apps/kos/ui/sky").shade(Screen.bb, x, y, w, h, dark) end end

local function touches(r, k) return r:intersectWith(Geom:new{ x = k.x, y = k.y, w = k.w, h = k.h }) and true or false end

--- The layers that keep a copy of what lies under them and put it back later (pointer, marks): none when nothing of it lies in `r`, else all
-- of them, from below, for one may have kept a piece of another. nil: they can't be lifted and painted again there, because something lies
-- over them or one keeps the whole screen (a drag).
local function keepers(r)
    local stack, out, touched, free = ui()._window_stack, {}, false, true
    for i, e in ipairs(stack) do
        local o = e.widget
        local all = o.keeps and o.keeps() or {}
        if all == true then return nil end
        if #all > 0 then out[#out + 1] = o end
        for _k, k in ipairs(all) do
            touched = touched or touches(r, k)
            for n = i + 1, free and #stack or 0 do
                local above = stack[n].widget
                local p = placeOf(above)
                if not above.keeps and (not above.invisible or above.is_keyboard) and (not p or touches(p, k)) then free = false end
            end
        end
    end
    if not touched then return {} end
    return free and out or nil
end

--- Lens and blur ask before the round: after this UIManager._dirty holds each window whose change they have to show.
function Own.settle(um) if next(um._dirty) then Own.before(um) end end

function Own.able(w, part)
    local bb = Screen.bb
    if bb:getRotation() ~= 0 or not BYTES[bb:getType()] then return false end
    local ws = workspace(w)
    if ws and not w.rect then return false end
    local r = part and inside(part) or roomOf(w)
    if mirrored(r) or not keepers(r) then return false end
    if not ws then return true end
    return not ws.move and not (w.place == "float" and ws.maximized ~= w and (w.opacity or 1) < 1) and not w.blueprint_view
end

--- Where the window is, and what lies over it, from below: { { widget, x, y, rect or nil, pane's workspace or nil }, … }. nil: nobody sees it.
local function over(w, part)
    local stack, ws = ui()._window_stack, workspace(w)
    local base, at = ws or w, nil
    for i = #stack, 1, -1 do
        if stack[i].widget == base then at = i break end
        if stack[i].widget.covers_fullscreen then return nil end
    end
    if not at then return nil end
    local room, list = roomOf(w), {}
    local X, Y = stack[at].x, stack[at].y
    if part and mirrored(room) then room = inside(part) end -- the keyboard's picture is somewhere else
    if ws then
        local found = false
        for _i, pane in ipairs(ws) do
            if found then
                local r = Geom:new{ x = X + pane.rect.x, y = Y + pane.rect.y, w = pane.rect.w, h = pane.rect.h }
                if r:intersectWith(room) then list[#list + 1] = { pane, X, Y, r, ws } end
            end
            found = found or pane == w
        end
        if not found then return nil end
        local bar = ws.bar_widget
        if bar then
            local h = bar:getSize().h
            local r = Geom:new{ x = X, y = Y + ws.dimen.h - h, w = ws.dimen.w, h = h }
            if r:intersectWith(room) then list[#list + 1] = { bar, r.x, r.y, r } end
        end
    end
    for i = at + 1, #stack do
        local o = stack[i].widget
        local r = placeOf(o)
        if (not o.invisible or o.is_keyboard) and (not r or r:intersectWith(room)) then list[#list + 1] = { o, stack[i].x, stack[i].y, r } end
    end
    return list, room, X, Y
end

local function paintPane(ws, pane, bb, X, Y)
    pane:paintTo(bb, X + pane.rect.x, Y + pane.rect.y)
    if pane.place == "float" and pane ~= ws.maximized then ws:_paintGrip(bb, X, Y, pane.rect, pane.bar_low) end
end

local function scratch(bb)
    local w, h, page = bb:getWidth(), bb:getHeight(), pages[depth]
    if page and (page:getWidth() ~= w or page:getHeight() ~= h or page:getType() ~= bb:getType()) then page:free() page = nil end
    page = page or BB.new(w, h, bb:getType())
    pages[depth] = page
    page:setInverse(bb:getInverse())
    return page
end

local function same(a, b)
    return a == b or a and b and a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

--- The kept shape, when it still holds.
local function holds(c, list, room)
    if not c or #c.list ~= #list or not same(c.room, room) or c.inverse ~= Screen.bb:getInverse() or c.width ~= Screen.bb:getWidth() then return end
    for i, o in ipairs(list) do
        local was = c.list[i]
        if was[1] ~= o[1] or was[2] ~= o[2] or was[3] ~= o[3] or not same(was[4], o[4]) then return end
        if o[5] and (o[1].place ~= was.place or (o[1].opacity or 1) ~= was.opacity or (o[5].maximized == o[1]) ~= was.maximized) then return end
    end
    return c
end

local function kept(w, list, room)
    local hit = holds(covers[w], list, room)
    if hit then return hit end
    for _w, c in pairs(covers) do -- the same things lie over another window of the same place: the same shape
        if holds(c, list, room) then covers[w] = c return c end
    end
end

local function filled(byte) return setmetatable({}, { __index = function(t, n) t[n] = byte:rep(n) return t[n] end }) end
local NOTHING, ALL = filled("\0"), filled("\255") -- so many bytes of a part that nobody has painted, black and white

--- Does one window over it cover it whole, without asking for a shape? At round corners something can be seen.
local function buried(list, room)
    for _i, o in ipairs(list) do
        local pane, r, ws = o[1], o[4], o[5]
        if ws and ws.maximized ~= pane and pane.place == "float" then
            local e = require("apps/kos/ui/quantum").scale(8)
            if (pane.opacity or 1) == 1 and room.x >= r.x + e and room.y >= r.y + e and room.x + room.w <= r.x + r.w - e and room.y + room.h <= r.y + r.h - e then return true end
        elseif ws and r:contains(room) then return true end
    end
    return false
end

--- Can nothing of `part` be seen, by the kept shape?
local function shut(c, part)
    for _i, f in ipairs(c.free) do
        if f[1] < part.x + part.w and f[2] < part.y + part.h and f[1] + f[3] > part.x and f[2] + f[4] > part.y then return false end
    end
    for _i, d in ipairs(c.soft) do
        if d[1] >= part.x and d[2] >= part.y and d[1] < part.x + part.w and d[2] < part.y + part.h then return false end
    end
    return true
end

function Own.covered(w)
    if not Own.able(w) then return false end -- the keyboard shows it, or it is being moved
    local list, room = over(w)
    if not list then return true end
    if room.w <= 0 or room.h <= 0 then return true end
    if #list == 0 then return false end
    if buried(list, room) then return true end
    local c = kept(w, list, room)
    return c ~= nil and shut(c, room)
end

--- Asks what lies over the window for its shape. c.free: rectangles where nothing is; c.soft: single places that something shines through.
local function shape(w, list, room)
    local bb = Screen.bb
    local s, bytes = scratch(bb), BYTES[bb:getType()]
    local c = { list = list, room = room, inverse = bb:getInverse(), width = bb:getWidth(), free = {}, soft = {}, over = {} }
    local x1, y1, x2, y2 = room.x + room.w, room.y + room.h, room.x, room.y -- only there something can lie over it
    for _i, o in ipairs(list) do
        local r = o[4] and inside(o[4]):intersect(room) or room
        x1, y1, x2, y2 = math.min(x1, r.x), math.min(y1, r.y), math.max(x2, r.x + r.w), math.max(y2, r.y + r.h)
        c.over[o[1]] = true
        if o[5] then o.place, o.opacity, o.maximized = o[1].place, o[1].opacity or 1, o[5].maximized == o[1] end
    end
    local W, H, stride = x2 - x1, y2 - y1, tonumber(s.stride)
    local data = ffi.cast("uint8_t *", s.data)
    local function on(value)
        for y = y1, y2 - 1 do ffi.fill(data + y * stride + x1 * bytes, W * bytes, value) end
        for _i, o in ipairs(list) do
            if o[5] then paintPane(o[5], o[1], s, o[2], o[3]) else o[1]:paintTo(s, o[2], o[3], true, true) end
        end
    end
    on(0)
    local black = ffi.new("uint8_t[?]", W * H * bytes)
    for y = 0, H - 1 do ffi.copy(black + y * W * bytes, data + (y1 + y) * stride + x1 * bytes, W * bytes) end
    on(255)
    local function add(x, y, wide, high) if wide > 0 and high > 0 then c.free[#c.free + 1] = { x, y, wide, high } end end
    add(room.x, room.y, room.w, y1 - room.y)
    add(room.x, y1, x1 - room.x, H)
    add(x2, y1, room.x + room.w - x2, H)
    add(room.x, y2, room.w, room.y + room.h - y2)
    local colours, last, since = math.min(bytes, 3), nil, 0
    local function close(row)
        for i = 1, last and #last or 0, 2 do add(x1 + last[i], y1 + since, last[i + 1] - last[i], row - since) end
    end
    -- Whole pieces of a row are compared at once, and only a piece with something in it is halved: pixel by pixel in Lua this took 98 % of a
    -- painting on Android, where the line for spoken text lies over every page (measured 2027-01-01).
    local a, b, y, runs, from
    local function part(x, to)
        local n = (to - x) * bytes
        if n > 16 then
            local dark, bright = ffi.string(a + x * bytes, n), ffi.string(b + x * bytes, n)
            if dark == bright then -- nothing shines through
                if from then runs[#runs + 1] = from runs[#runs + 1] = x from = nil end
            elseif dark == NOTHING[n] and bright == ALL[n] then from = from or x
            else
                local half = math.floor((x + to) / 2)
                part(x, half)
                part(half, to)
            end
            return
        end
        for i = x, to - 1 do
            local through, shut = true, true
            for k = i * bytes, i * bytes + colours - 1 do
                local d = b[k] - a[k]
                if d ~= 255 then through = false end
                if d ~= 0 then shut = false end
            end
            if through then from = from or i
            else
                if from then runs[#runs + 1] = from runs[#runs + 1] = i from = nil end
                if not shut then
                    local dot = { x1 + i, y1 + y }
                    for k = 0, colours - 1 do dot[3 + 2 * k], dot[4 + 2 * k] = a[i * bytes + k], (b[i * bytes + k] - a[i * bytes + k]) / 255 end
                    c.soft[#c.soft + 1] = dot
                end
            end
        end
    end
    for row = 0, H - 1 do
        y, a, b, runs, from = row, black + row * W * bytes, data + (y1 + row) * stride + x1 * bytes, {}, nil
        if W > 0 then part(0, W) end
        if from then runs[#runs + 1] = from runs[#runs + 1] = W end
        local equal = last and #last == #runs
        for i = 1, equal and #runs or 0 do equal = equal and last[i] == runs[i] end
        if not equal then close(row) last, since = runs, row end
    end
    close(H)
    covers[w] = c
    return c
end

--- Copies what can be seen of `part` from the scratch page to the screen.
local function put(c, s, part, dark)
    local bb = Screen.bb
    for _i, f in ipairs(c.free) do
        local x, y = math.max(f[1], part.x), math.max(f[2], part.y)
        local w, h = math.min(f[1] + f[3], part.x + part.w) - x, math.min(f[2] + f[4], part.y + part.h) - y
        if w > 0 and h > 0 then
            bb:blitFrom(s, x, y, x, y, w, h)
            shade(dark, x, y, w, h)
        end
    end
    if #c.soft == 0 then return end
    local bytes, to, from, stride, other = BYTES[bb:getType()], ffi.cast("uint8_t *", bb.data), ffi.cast("uint8_t *", s.data), tonumber(bb.stride), tonumber(s.stride)
    for _i, dot in ipairs(c.soft) do
        local x, y = dot[1], dot[2]
        if x >= part.x and y >= part.y and x < part.x + part.w and y < part.y + part.h then
            for k = 0, math.min(bytes, 3) - 1 do
                to[y * stride + x * bytes + k] = math.floor(dot[3 + 2 * k] + dot[4 + 2 * k] * from[y * other + x * bytes + k] + 0.5)
            end
        end
    end
end

--- may_ask: now what lies over it can be asked for its shape. Returns "painted", "hidden" or "ask".
local function paintAlone(w, part, paint, may_ask)
    local list, room, X, Y = over(w, part)
    if not list then return "hidden" end
    part = part and inside(part):intersect(room) or room
    if part.w <= 0 or part.h <= 0 then return "hidden" end
    if buried(list, room) then return "hidden" end
    local c = #list > 0 and kept(w, list, room)
    if c and shut(c, part) then return "hidden" end
    local bb = Screen.bb
    local dark = require("apps/kos/ui/motion").darkness(workspace(w) or w)
    local lifted = keepers(part)
    if not lifted then -- one of them has just come under something: everything, with the next picture
        ui():nextTick(function() ui():setDirty("all", "ui") end)
        return "hidden"
    end
    local function lift() for i = #lifted, 1, -1 do lifted[i].lift() end end
    local function lay() for _i, o in ipairs(lifted) do o:paintTo(bb, 0, 0) end end
    if #list == 0 then
        lift()
        paint(bb, X, Y)
        shade(dark, part.x, part.y, part.w, part.h)
        lay()
        return "painted", part
    end
    if not c then
        if not may_ask then return "ask", part end
        c = shape(w, list, room)
        if shut(c, part) then return "hidden" end
    end
    lift()
    local s = scratch(bb)
    s:blitFrom(bb, part.x, part.y, part.x, part.y, part.w, part.h) -- round corners show what was there
    paint(s, X, Y)
    put(c, s, part, dark)
    lay()
    return "painted", part
end

local function alone(...)
    depth = depth + 1
    local ok, how, seen = pcall(paintAlone, ...)
    depth = depth - 1
    if not ok then error(how, 0) end
    return how, seen
end

--- The refresh of something that was painted alone: no shape has changed.
function Own.quietly(f, ...)
    quiet = true
    local ok, err = pcall(f, ...)
    quiet = false
    if not ok then error(err, 0) end
end

function Own.paint(w, part, paint)
    if not Own.able(w, part) then return false end
    local um = ui()
    Kept().outdate(workspace(w) or w, part or roomOf(w)) -- its picture doesn't have this
    Screen:beforePaint()
    local how, seen = alone(w, part, paint)
    if how == "hidden" then return true end
    if how == "ask" then
        um._dirty[{ own = w, part = part, paint = paint }] = true
    elseif not require("device"):hasEinkScreen() then
        require("apps/kos/ui/sky").only(Screen, seen.x, seen.y, seen.w, seen.h)
        return true
    end
    Own.quietly(um.setDirty, um, nil, "ui", seen)
    return true
end

function Own.quiet() return quiet end

function Own.changed(widget, region)
    if quiet or not next(covers) then return end
    for w, c in pairs(covers) do
        if widget == "all" or widget == nil and (not region or region:intersectWith(c.room)) or c.over[widget] then covers[w] = nil end
    end
end

--- What waits to be painted alone: { [window or order] = true }. What can't be is handed over to the usual way.
function Own.before(um)
    local out
    for key in pairs(um._dirty) do
        local pane, w = workspace(key), key.own or key
        if (pane or key.own or key.paints_alone) then
            if Own.able(w, key.part) then
                out = out or {}
                out[key] = true
            elseif not key.paints_alone then
                um._dirty[key] = nil
                out = out or {}
                out.usual = out.usual or {}
                table.insert(out.usual, pane or workspace(w) or w)
            end
        end
    end
    for _i, w in ipairs(out and out.usual or {}) do
        if w.covers_fullscreen then um._dirty[w] = true else um:setDirty("all") end
    end
    if out then out.usual = nil end
    return out
end

--- first: the lowest window that was painted the usual way, with all over it; nil: none. Returns true when something was painted.
function Own.pass(um, waiting, first)
    local order, painted = {}, false
    for key in pairs(waiting) do
        local w = key.own or key
        local ws = workspace(w)
        for i, e in ipairs(um._window_stack) do
            if e.widget == (ws or w) then
                local n = 0
                for k, pane in ipairs(ws or {}) do if pane == w then n = k end end
                if (not first or i < first) and (not ws or n > 0) then order[#order + 1] = { key = key, at = i * 1000 + n } end
            end
        end
        if not key.paints_alone then um._dirty[key] = nil end
    end
    table.sort(order, function(a, b) return a.at < b.at end)
    for _i, o in ipairs(order) do
        local key = o.key
        local w = key.own or key
        local ws = workspace(w)
        um._painting = w
        Screen:beforePaint()
        local how = alone(w, key.part, key.paint or function(bb, X, Y)
            if ws then
                paintPane(ws, w, bb, X, Y)
                Kept().outdate(ws, key.part or roomOf(w))
            else Kept().paint(um, w, bb, X, Y, um._dirty[w], false) end
        end, true)
        if how == "painted" then
            painted = true
            um._dirty[key] = nil
        end
    end
    return painted
end

return Own
