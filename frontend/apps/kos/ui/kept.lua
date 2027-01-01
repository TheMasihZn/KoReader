-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What was drawn once is kept as a picture and only shown again (functions/keptPictures.function).

masih, 2027-01-01: "once Lua has drawn something, it is kept, and needn't be drawn again. I only want an image viewer that shows that
picture. And each part of it that became invalid is on a map: one plain colour, which shows that this part should have been updated, but live
updating is off in Settings."

Each window that fills the screen (Home, a program, Settings) has its last picture and a map: the rectangles that changed since. When a menu
or a question over it closes, or the window comes back, the picture is copied. With changes on the map the window is painted anew; with live
updating off the old picture stays and the changed parts have one colour, until the window is touched.

    Kept.paint(um, w, bb, x, y, …)   paints a window for UIManager: from the picture if it can, else by w:paintTo, and keeps that
    Kept.show(w)                     is its picture good? Then the window counts as "uncovered", not as changed (UIManager:close)
    Kept.has(w)                      a page that was behind another page counts as "behind": its last picture at once, then it is painted,
                                     because what it says may be old (Home lists the open windows)
    Kept.outdate(w, region)          this part changed (nil: all of it)
    Kept.told(um, widget, region)    UIManager:setDirty was called
    Kept.forget(w)
    Kept.live(), Kept.LIVE_KEY       the switch "Update menus live"
    Kept.add(list, r), Kept.owner(rects, r)     pure
Tested by tools/windowTests/keptpicture.lua.
]]

local BB = require("ffi/blitbuffer")
local Geom = require("ui/geometry")
local time = require("ui/time")
local Screen = require("device").screen

local Kept = { LIVE_KEY = "kos_live_menus", LOOK = 1, shown = 0, painted = 0, late = 0 } -- LOOK: s without a touch before the second look

local pictures = setmetatable({}, { __mode = "k" }) -- [window] = { bb, w, h, inverse, map = {} or nil, at }
local touched_at = 0

---------------------------------------------------------------- pure

--- The map: a rectangle is added; those that it covers go, one that covers it stays. More than 24 become one.
function Kept.add(list, r)
    for i = #list, 1, -1 do
        local o = list[i]
        if o.x <= r.x and o.y <= r.y and o.x + o.w >= r.x + r.w and o.y + o.h >= r.y + r.h then return list end
        if r.x <= o.x and r.y <= o.y and r.x + r.w >= o.x + o.w and r.y + r.h >= o.y + o.h then table.remove(list, i) end
    end
    list[#list + 1] = { x = r.x, y = r.y, w = r.w, h = r.h }
    if #list > 24 then
        local x1, y1, x2, y2 = math.huge, math.huge, 0, 0
        for _i, o in ipairs(list) do x1, y1, x2, y2 = math.min(x1, o.x), math.min(y1, o.y), math.max(x2, o.x + o.w), math.max(y2, o.y + o.h) end
        for i = #list, 1, -1 do list[i] = nil end
        list[1] = { x = x1, y = y1, w = x2 - x1, h = y2 - y1 }
    end
    return list
end

--- Somebody painted r straight on the screen. rects: where the windows over a page lie, { x, y, w, h } each. True when one of them holds all
-- of r: then it was painted there, and the page below is as it was.
function Kept.owner(rects, r)
    for _i, o in ipairs(rects) do
        if o.x <= r.x and o.y <= r.y and o.x + o.w >= r.x + r.w and o.y + o.h >= r.y + r.h then return true end
    end
    return false
end

---------------------------------------------------------------- live

local function setting(key) return not rawget(_G, "G_reader_settings") or G_reader_settings:nilOrTrue(key) end

function Kept.live() return setting(Kept.LIVE_KEY) end

local function can(w) return w.covers_fullscreen and not w.private and Screen.bb:getRotation() == 0 end

local function good(w)
    local p = pictures[w]
    if not p or not can(w) then return end
    local bb = Screen.bb
    if p.w ~= bb:getWidth() or p.h ~= bb:getHeight() or p.inverse ~= bb:getInverse() or p.bb:getType() ~= bb:getType() then return end
    return p
end

-- As many pictures as fit into a fiftieth of the memory of this device; the one not seen for the longest time goes.
local room
local function most(bytes)
    if not room then
        local f = io.open("/proc/meminfo", "r")
        room = (f and tonumber(f:read("*a"):match("MemTotal:%s*(%d+)")) or 2e6) * 1024 / 50
        if f then f:close() end
    end
    return math.max(2, math.floor(room / bytes))
end

Kept.most = most -- apps/kos/lastframe.lua keeps programs that were closed, as many again

function Kept.forget(w)
    local p = pictures[w]
    if p then p.bb:free() pictures[w] = nil end
end

local function keep(w, from)
    local p = pictures[w]
    local wide, high = from:getWidth(), from:getHeight()
    if p and (p.w ~= wide or p.h ~= high or p.bb:getType() ~= from:getType()) then Kept.forget(w) p = nil end
    if not p then
        local n, oldest = 0, nil
        for o, q in pairs(pictures) do
            n = n + 1
            if not oldest or q.at < pictures[oldest].at then oldest = o end
        end
        if n >= most(wide * high * 4) then Kept.forget(oldest) end
        p = { bb = BB.new(wide, high, from:getType()), w = wide, h = high }
        pictures[w] = p
    end
    p.bb:setInverse(from:getInverse())
    p.inverse = from:getInverse()
    p.bb:blitFrom(from)
    p.map, p.at = nil, time.now()
end

--- A window comes back into sight. True: its picture can be shown, so nothing has to be painted for that alone.
function Kept.show(w)
    local p = good(w)
    return p ~= nil and (not p.map or not Kept.live())
end

function Kept.has(w) return good(w) ~= nil end

function Kept.outdate(w, region)
    local p = pictures[w]
    if not p then return end
    local all = { x = 0, y = 0, w = p.w, h = p.h }
    p.map = Kept.add(p.map or {}, region and region.w and { x = region.x, y = region.y, w = region.w, h = region.h } or all)
end

--- Something was painted or said to have changed. `widget` nil: straight on the screen, whoever lies there.
function Kept.told(um, widget, region)
    if not next(pictures) or Kept.closing and not widget then return end
    if widget == "all" then
        for w in pairs(pictures) do Kept.outdate(w) end
    elseif widget then
        Kept.outdate(widget, region)
    else
        local over = {}
        for i = #um._window_stack, 1, -1 do
            local w = um._window_stack[i].widget
            if pictures[w] then
                if not region or not Kept.owner(over, region) then Kept.outdate(w, region) end
            end
            if w.covers_fullscreen then break end -- those further down aren't there to be painted on
            local d = w.is_keyboard and w.placement_rect or w.movable and w.movable.dimen or w.dimen
            if d and d.w and ((d.x or 0) ~= 0 or (d.y or 0) ~= 0) then over[#over + 1] = d end
        end
    end
end

local function colour()
    local ok, c = pcall(function() return require("apps/kos/winstyle").unmade() end)
    return ok and c or BB.COLOR_GRAY
end

-- The map on the picture. A change of all of it: the picture stays as it is, with a small mark in the upper corner.
local function marks(bb, p)
    local c = colour()
    for _i, r in ipairs(p.map or {}) do
        if r.w * r.h >= p.w * p.h * 0.9 then
            local q = math.floor(math.min(p.w, p.h) / 40)
            bb:paintRectRGB32(0, 0, q, q, c)
        else
            bb:paintRectRGB32(r.x, r.y, r.w, r.h, c)
        end
    end
end

-- The second look: many programs change something and rely on being painted again when a question closes. Once nobody has touched
-- anything for a second, the window is painted beside the screen; when it looks different, that is shown.
local looking = {}
local front
local function look(um, w)
    if looking[w] then return end
    looking[w] = true
    local function again()
        local rest = time.to_s(time.now() - touched_at)
        if rest < Kept.LOOK then return um:scheduleIn(Kept.LOOK - rest + 0.01, again) end
        looking[w] = nil
        local p = good(w)
        if not p or p.map or um._dirty[w] or not Kept.live() then return end
        local top -- is it still the page that is seen?
        for i = #um._window_stack, 1, -1 do if um._window_stack[i].widget.covers_fullscreen then top = um._window_stack[i] break end end
        if not top or top.widget ~= w then return end
        local page = BB.new(p.w, p.h, p.bb:getType())
        page:setInverse(p.inverse)
        page:blitFrom(p.bb)
        local ok = pcall(w.paintTo, w, page, top.x, top.y, true, false)
        local n = tonumber(page.stride) * p.h
        local ffi = require("ffi")
        local differs = ok and ffi.string(page.data, n) ~= ffi.string(p.bb.data, n)
        page:free()
        if differs then
            Kept.late = Kept.late + 1
            um:setDirty(w, "ui")
        end
    end
    um:scheduleIn(Kept.LOOK, again)
end

-- Is w the page that is seen?
function front(um, w)
    for i = #um._window_stack, 1, -1 do if um._window_stack[i].widget.covers_fullscreen then return um._window_stack[i].widget == w end end
    return false
end

--- UIManager paints a window. why: um._dirty[w]: true, or "uncovered" when only something over it went away, or "behind".
function Kept.paint(um, w, bb, x, y, why, below)
    if why == "behind" and good(w) then
        bb:blitFrom(pictures[w].bb)
        Kept.shown = Kept.shown + 1
        return um:nextTick(function() if front(um, w) and not um._dirty[w] then um:setDirty(w, "ui") end end)
    end
    local p = why == "uncovered" and good(w)
    if p and Kept.show(w) then
        bb:blitFrom(p.bb)
        if p.map then marks(bb, p) end
        p.at = time.now()
        Kept.shown = Kept.shown + 1
        look(um, w)
        return
    end
    w:paintTo(bb, x, y, why, below)
    Kept.painted = Kept.painted + 1
    if can(w) then keep(w, bb) end
end

--- A touch or key: what the map of the page in front holds is painted now.
function Kept.touched(um)
    touched_at = time.now()
    if Kept.live() then return end
    for i = #um._window_stack, 1, -1 do
        local w = um._window_stack[i].widget
        local p = pictures[w]
        if p and p.map then um._dirty[w] = true um:setDirty(nil, "ui") return end
        if w.covers_fullscreen then return end
    end
end

--- Live updating is off: a window that changes by itself is not painted; its picture gets the mark. True: done.
function Kept.wait(um, w, region)
    if Kept.live() or type(w) ~= "table" or time.now() - touched_at < time.s(2) then return false end
    local p = good(w)
    if not p or um._dirty[w] == true then return false end
    Kept.outdate(w, region)
    um._dirty[w] = "uncovered"
    return true
end

--- For the test: nobody has touched anything for long.
function Kept.long_ago() touched_at = 0 end

return Kept
