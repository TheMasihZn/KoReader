-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Full screen with a blueprint: every program fills the screen, and its content lies on a drawing board that can be zoomed
and moved.

The button "full" of the window bar (Windows.fullView) turns it on and off, for each kind of window alike:

* Windows that UniOS draws itself, the open book too: the content is painted on a sheet of its own (`View`), and the
  piece in view is copied from it, larger or smaller. Content that is longer than the window lies on the sheet whole.
* Android screens (IntelliJ, Linux programs, web pages): the launcher moves them itself, zn.masih.motion.board.Blueprint, with
  the same rules and the numbers below. Here is only what the bar needs of it.

Two fingers zoom and move. One finger moves the sheet as soon as it doesn't lie exactly in its place; taps and holds
always reach the program, and so does a drag that begins with a hold. Three fingers go on resizing the window.

`move`, `zoomAt`, `settle`, `toSheet` and `lines` are pure (tests/kos/blueprinttest.lua).
How it works in words: functions/blueprint.function.
]]

local Quantum = require("apps/kos/ui/quantum")
local Blueprint = {
    MIN = 0.25, MAX = 8, -- how small and how large
    STEP = 1.5,          -- one tap on a zoom button
    KEEP_DP = 64,        -- as much of the sheet stays in view
    NEAR_DP = 24,        -- so close to its place it falls into it
    GRID_DP = 24,        -- a square of the board at 100 %
    LONGEST = 4,         -- a sheet is at most as high as so many windows; longer content gets pages
}

---------------------------------------------------------------- pure

-- A place: { z = zoom, x, y = where the corner of the sheet lies in the room }. sheet, room: { w, h }.

local function clamp(v, low, high) return math.max(low, math.min(high, v)) end

function Blueprint.home() return { z = 1, x = 0, y = 0 } end
function Blueprint.isHome(p) return p.z == 1 and p.x == 0 and p.y == 0 end

--- Moves the sheet, but never out of view.
function Blueprint.move(p, dx, dy, sheet, room, keep)
    local w, h = sheet.w * p.z, sheet.h * p.z
    local kx, ky = math.min(keep, w, room.w), math.min(keep, h, room.h)
    return { z = p.z, x = clamp(p.x + dx, kx - w, room.w - kx), y = clamp(p.y + dy, ky - h, room.h - ky) }
end

--- Zooms to z. What lay at (fx, fy) of the room lies at (tx, ty) afterwards; without these two it stays there.
function Blueprint.zoomAt(p, z, fx, fy, sheet, room, keep, tx, ty)
    z = clamp(z, Blueprint.MIN, Blueprint.MAX)
    local k = z / p.z
    return Blueprint.move({ z = z, x = (tx or fx) - (fx - p.x) * k, y = (ty or fy) - (fy - p.y) * k }, 0, 0, sheet, room, keep)
end

--- The fingers are up: nearly 100 % becomes 100 %, and a sheet that nearly lies in its place falls into it.
function Blueprint.settle(p, near)
    if math.abs(p.z - 1) > 0.04 then return p end
    if math.abs(p.x) <= near and math.abs(p.y) <= near then return Blueprint.home() end
    return { z = 1, x = p.x, y = p.y }
end

--- A point of the room, on the sheet.
function Blueprint.toSheet(p, x, y) return (x - p.x) / p.z, (y - p.y) / p.z end

--- Where the lines of the board lie along one side of the room: { { at, strong }, … }. They keep to the sheet, and
-- their distance stays between one and two squares however far one zooms.
function Blueprint.lines(offset, z, length, square)
    local step = square * z
    while step < square do step = step * 2 end
    while step >= square * 2 do step = step / 2 end
    local out, n = {}, math.ceil(-offset / step)
    while offset + n * step < length do
        out[#out + 1] = { math.floor(offset + n * step), n % 5 == 0 }
        n = n + 1
    end
    return out
end

--- What the bar says.
function Blueprint.percent(z) return string.format("%d%%", math.floor(z * 100 + 0.5)) end

---------------------------------------------------------------- the sheet of a window

local function dp(n) return Quantum.scale(n) end

--- The content area of a window that is shown as a blueprint. `state` outlives it: the window builds its content anew
-- when it changes, and the sheet stays where it was.
local View

local function newClass()
    local Geom = require("ui/geometry")
    local WidgetContainer = require("ui/widget/container/widgetcontainer")
    View = WidgetContainer:extend{ state = nil, pane = nil, width = 0, height = 0 }

    function View:init()
        self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
        local size = self[1]:getSize()
        self.sheet = { w = self.width, h = math.max(self.height, math.min(size and size.h or 0, self.height * Blueprint.LONGEST)) }
        self.state.place = Blueprint.move(self.state.place, 0, 0, self.sheet, self.dimen, dp(Blueprint.KEEP_DP))
        self.stale = true
    end

    function View:getSize() return self.dimen end

    --- Does the content lie as in an ordinary window? Then it is painted straight on the screen.
    function View:plain() return Blueprint.isHome(self.state.place) and self.sheet.h <= self.height end

    -- The sheet is counted from the screen's corner like the window, so that every widget knows its usual place.
    function View:_paintSheet(like, x, y)
        local w, h = x + self.sheet.w, y + self.sheet.h
        local s = self.paper
        if s and (s:getWidth() ~= w or s:getHeight() ~= h or s:getType() ~= like:getType()) then s:free() s = nil end
        if not s then
            s = require("ffi/blitbuffer").new(w, h, like:getType())
            self.paper, self.stale = s, true
        end
        if s:getInverse() ~= like:getInverse() then s:setInverse(like:getInverse()) self.stale = true end
        if not self.stale and self.moving then return s end
        s:paintRect(x, y, self.sheet.w, self.sheet.h, require("ffi/blitbuffer").COLOR_WHITE)
        self[1]:paintTo(s, x, y)
        self.stale = nil
        return s
    end

    function View:_paintBoard(bb, x, y)
        local Blitbuffer = require("ffi/blitbuffer")
        local d, p = self.dimen, self.state.place
        local screen = require("device").screen
        local colour = screen:isColorEnabled()
        -- The night look turns the whole page round; the board stays blue.
        local function shade(r, g, b, grey)
            if not colour then return grey end
            local c = Blitbuffer.ColorRGB32(r, g, b, 0xFF)
            return screen.night_mode and c:invert() or c
        end
        local ground = shade(0x12, 0x3A, 0x63, Blitbuffer.COLOR_GRAY_E)
        local fine = shade(0x1F, 0x4C, 0x7A, Blitbuffer.COLOR_LIGHT_GRAY)
        local strong = shade(0x3C, 0x6F, 0xA3, Blitbuffer.COLOR_DARK_GRAY)
        local function fill(...) if colour then bb:paintRectRGB32(...) else bb:paintRect(...) end end
        fill(x, y, d.w, d.h, ground)
        local across = Blueprint.lines(p.x, p.z, d.w, dp(Blueprint.GRID_DP))
        local down = Blueprint.lines(p.y, p.z, d.h, dp(Blueprint.GRID_DP))
        for _, heavy in ipairs{ false, true } do -- the strong lines lie over the fine ones
            local c = heavy and strong or fine
            for _, l in ipairs(across) do if l[2] == heavy then fill(x + l[1], y, 1, d.h, c) end end
            for _, l in ipairs(down) do if l[2] == heavy then fill(x, y + l[1], d.w, 1, c) end end
        end
    end

    function View:paintTo(bb, x, y)
        local d = self.dimen
        d.x, d.y = x, y
        if self:plain() then
            self.moving, self.stale = nil, true
            self[1]:paintTo(bb, x, y)
            return
        end
        local paper, p = self:_paintSheet(bb, x, y), self.state.place
        self.moving = nil
        -- Whole pixels of the sheet that are at least partly in view, and where they lie.
        local x0, y0 = math.max(0, math.floor(-p.x / p.z)), math.max(0, math.floor(-p.y / p.z))
        local x1 = math.min(self.sheet.w, math.ceil((d.w - p.x) / p.z))
        local y1 = math.min(self.sheet.h, math.ceil((d.h - p.y) / p.z))
        local covers = p.x <= 0 and p.y <= 0 and p.x + self.sheet.w * p.z >= d.w and p.y + self.sheet.h * p.z >= d.h
        if not covers then self:_paintBoard(bb, x, y) end
        if x1 <= x0 or y1 <= y0 then return end
        local tx, ty = math.floor(p.x + x0 * p.z + 0.5), math.floor(p.y + y0 * p.z + 0.5)
        local tw = math.max(1, math.floor(p.x + x1 * p.z + 0.5) - tx)
        local th = math.max(1, math.floor(p.y + y1 * p.z + 0.5) - ty)
        local piece = paper
        local sx, sy = x + x0, y + y0
        if p.z ~= 1 then
            local part = paper:viewport(sx, sy, x1 - x0, y1 - y0)
            piece = require("ffi/mupdf").scaleBlitBuffer(part, tw, th)
            piece:setInverse(paper:getInverse())
            sx, sy = 0, 0
        end
        -- cut off at the edge of the room
        local cx, cy = math.max(0, -tx), math.max(0, -ty)
        local w, h = math.min(tw - cx, d.w - tx - cx), math.min(th - cy, d.h - ty - cy)
        bb:blitFrom(piece, x + tx + cx, y + ty + cy, sx + cx, sy + cy, w, h)
        if piece ~= paper then piece:free() end
    end

    --- The place that a rectangle of the sheet has on the screen (UIManager asks when a button flashes).
    function View:getCropRegion()
        local view = self
        return { intersect = function(_, r)
            local d, p = view.dimen, view.state.place
            local x, y = math.floor(d.x + p.x + (r.x - d.x) * p.z), math.floor(d.y + p.y + (r.y - d.y) * p.z)
            return Geom:new{ x = x, y = y, w = math.ceil(r.w * p.z), h = math.ceil(r.h * p.z) }:intersect(d)
        end }
    end

    -- A touch, where the sheet has that place. nil: beside the sheet.
    function View:_onSheet(ges)
        local d, p = self.dimen, self.state.place
        local out = setmetatable({}, { __index = ges })
        for _, key in ipairs{ "pos", "start_pos", "end_pos" } do
            local q = ges[key]
            if q then
                local sx, sy = Blueprint.toSheet(p, q.x - d.x, q.y - d.y)
                if key == "pos" and (sx < 0 or sy < 0 or sx >= self.sheet.w or sy >= self.sheet.h) then return nil end
                out[key] = Geom:new{ x = math.floor(d.x + sx), y = math.floor(d.y + sy), w = q.w, h = q.h }
            end
        end
        return out
    end

    function View:_pass(ges)
        local there = self:_onSheet(ges)
        if not there then return false end
        return WidgetContainer.propagateEvent(self, require("ui/event"):new("Gesture", there))
    end

    function View:setPlace(p, done)
        local s = self.state
        if done then p = Blueprint.settle(p, dp(Blueprint.NEAR_DP)) end
        if p.z == s.place.z and p.x == s.place.x and p.y == s.place.y and not done then return end
        s.place = p
        self.moving = not done or nil -- the last picture shows the program as it is by then
        self.pane.workspace:blueprintMoved(self.pane, done)
    end

    function View:moveBy(from, dx, dy, done)
        self:setPlace(Blueprint.move(from, dx, dy, self.sheet, self.dimen, dp(Blueprint.KEEP_DP)), done)
    end

    -- One finger moves the sheet.
    function View:_drag(ges)
        local kind, s = ges.ges, self.state
        if kind == "pan" and ges.start_pos then
            local key = ges.start_pos.x .. "," .. ges.start_pos.y
            if not s.from or s.from_key ~= key then s.from, s.from_key = s.place, key end
            self:moveBy(s.from, ges.pos.x - ges.start_pos.x, ges.pos.y - ges.start_pos.y)
        elseif kind == "swipe" and ges.end_pos then
            self:moveBy(s.from or s.place, ges.end_pos.x - ges.pos.x, ges.end_pos.y - ges.pos.y, true)
            s.from = nil
        elseif kind == "pan_release" then
            if s.from then self:setPlace(s.place, true) end
            s.from = nil
        else
            return false
        end
        return true
    end

    function View:handleEvent(event)
        local ges = event.handler == "onGesture" and event.args and event.args[1]
        if not (ges and ges.pos) then return WidgetContainer.handleEvent(self, event) end
        if self:plain() then return self[1]:handleEvent(event) end
        if self:_drag(ges) then return true end
        -- Held first, then dragged: that drag is for the program.
        local handled = self:_pass(ges)
        if not handled and ges.ges == "hold_pan" then
            handled = self:_pass(setmetatable({ ges = "pan" }, { __index = ges }))
        elseif not handled and (ges.ges == "hold_release" or ges.ges == "hold_pan_release") then
            handled = self:_pass(setmetatable({ ges = "pan_release" }, { __index = ges }))
        end
        return handled
    end

    function View:free()
        if self.paper then self.paper:free() self.paper = nil end
        WidgetContainer.free(self)
    end
end

--- The content of a window as a sheet on the board. (Workspace, when it builds a window.)
function Blueprint.view(pane, content, width, height)
    if not View then newClass() end
    local view = View:new{ state = pane.blueprint, pane = pane, width = width, height = height, content }
    pane.blueprint.view = view
    pane.cropping_widget = view -- buttons that paint themselves alone go through the sheet
    return view
end

---------------------------------------------------------------- the window

--- What a window needs while it is shown so. `native`: the launcher's name of the Android screen in it.
function Blueprint.new(native)
    return { place = Blueprint.home(), native = native, order = 0 }
end

function Blueprint.zoomOf(state) return state.place.z end

--- One tap on a button of the bar: larger, smaller, or 100 % in its place again (factor nil).
function Blueprint.tap(pane, factor)
    local s = pane.blueprint
    if not s then return end
    if s.native then -- the launcher does it, and says how large it is then
        s.order, s.factor = s.order + 1, factor or 0
        require("apps/kos/nativewindow").sync()
        return
    end
    local v = s.view
    if not v then return end
    if not factor then v:setPlace(Blueprint.home(), true) return end
    v:setPlace(Blueprint.zoomAt(s.place, s.place.z * factor, v.width / 2, v.height / 2, v.sheet, v.dimen, dp(Blueprint.KEEP_DP)), true)
end

--- What the launcher has to know: "z", and after a tap on a button "z3:1.5" (the third order: 1.5 times as large; 0: home).
function Blueprint.flag(state)
    if state.order == 0 then return "z" end
    return string.format("z%d:%.3f", state.order, state.factor)
end

---------------------------------------------------------------- two fingers (apps/kos/threefinger.lua hands them over)

-- The view under two fingers, when nothing lies over it.
local function viewInFront()
    local Workspace = package.loaded["apps/kos/workspace"]
    local ws = Workspace and Workspace.instance
    local pane = ws and ws.shown and ws.maximized
    local view = pane and pane.blueprint and pane.blueprint.view
    if not view then return end
    local stack = require("ui/uimanager")._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w == ws then return view end
        if not w.toast and not w._hosted and w.name ~= "VirtualKeyboard" then return end
    end
end

local pinch -- { view, from = place, x, y, spread }

--- `down`: the fingers on the screen, { [slot] = {x, y} }. Returns true when they are for the board: nobody else gets them
-- until all are up.
function Blueprint.fingers(down)
    local a, b, n
    n = 0
    for _, q in pairs(down) do
        n = n + 1
        if not a then a = q elseif not b then b = q end
    end
    if not pinch then
        if n ~= 2 then return false end
        local view = viewInFront()
        local d = view and view.dimen
        if not d then return false end
        for _, q in ipairs{ a, b } do
            if q.x < d.x or q.y < d.y or q.x >= d.x + d.w or q.y >= d.y + d.h then return false end
        end
        view.state.from = nil
        pinch = { view = view, from = view.state.place, x = (a.x + b.x) / 2 - d.x, y = (a.y + b.y) / 2 - d.y,
            spread = math.max(1, math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)) }
        return true, true
    end
    local view = pinch.view.state.view -- the window may have been built again meanwhile
    if n == 2 and not pinch.over then
        local d = view.dimen
        local spread = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
        view:setPlace(Blueprint.zoomAt(pinch.from, pinch.from.z * spread / pinch.spread, pinch.x, pinch.y, view.sheet, d,
            dp(Blueprint.KEEP_DP), (a.x + b.x) / 2 - d.x, (a.y + b.y) / 2 - d.y))
    elseif not pinch.over then
        pinch.over = true
        view:setPlace(view.state.place, true)
    end
    if n == 0 then pinch = nil end
    return true
end

--- A third finger came: it is no zoom.
function Blueprint.cancel()
    if not pinch then return end
    local view = pinch.view.state.view
    pinch = nil
    view:setPlace(view.state.place, true)
end

return Blueprint
