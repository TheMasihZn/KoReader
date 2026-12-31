-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Where you are in a list, and the way to another place: one thin line under the list (functions/seekBar.function).

Lists turn their pages like a book, by a swipe to the left or right. The line shows which part is seen. A tap or a
drag on it goes there, and only while a finger is on it does it get thicker and say the page. With a single page there
is nothing to say, so nothing is drawn.

    SeekBar:new{
        width = w,
        get = function() return page, pages end,          -- asked at every painting, so nothing has to be updated
        go = function(page) end,                          -- called while the finger moves, once per page
        hold = function() end,                            -- optional: a long press (type a page number, search)
        empty = "No items",                               -- optional: said when there are no pages at all
        exact = function(ratio) end,                      -- optional: instead of go, any place from 0 to 1
    }
]]

local Quantum = require("apps/kos/ui/quantum")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local Screen = Device.screen

local SeekBar = InputContainer:extend{ width = nil, get = nil, go = nil, hold = nil, empty = nil }

--- Pure: the page a finger at `ratio` (0 … 1 along the line) means.
function SeekBar.pageAt(ratio, pages)
    return math.max(1, math.min(pages, math.floor(ratio * pages) + 1))
end

--- Pure: start and length of the marked part on a line of `long`, at least `least` long. at, part: 0 … 1.
function SeekBar.mark(long, at, part, least)
    local size = math.min(long, math.max(least, long * part))
    local free = 1 - part
    return free > 0 and (long - size) * math.max(0, math.min(1, at / free)) or 0, size
end

--- The line under a long text. set(low, high) as KOReader's own scroll bars have it: the part that is seen, 0 … 1.
-- `reach` is how far above it a finger still hits it.
function SeekBar.forText(o)
    local low, high = 0, 1
    local bar
    bar = SeekBar:new{
        width = o.width, height = o.height, reach = o.reach, show_parent = o.show_parent, exact = o.scroll,
        get = function()
            if not bar.enable or high - low >= 1 then return 1, 1 end
            local pages = math.ceil(1 / math.max(high - low, 0.001) - 0.01)
            return high >= 0.999 and pages or math.min(pages, math.floor(low * pages + 0.01) + 1), pages
        end,
        part = function() return high - low end,
        where = function() return low end,
    }
    bar.enable = o.enable
    function bar.set(_, a, b) low, high = math.max(0, a), math.min(1, b) end
    return bar
end

local function dp(n) return Quantum.scale(n) end

function SeekBar:init()
    self.height = self.height or dp(40) -- what a finger can hit; the line in it is 2 dp thick
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    local range = function()
        local d = self.dimen
        return self.reach and Geom:new{ x = d.x, y = d.y - self.reach, w = d.w, h = d.h + self.reach } or d
    end
    self.ges_events = {}
    for name, ges in pairs{ SeekTap = "tap", SeekPan = "pan", SeekHoldPan = "hold_pan", SeekPanRelease = "pan_release",
        SeekHoldRelease = "hold_release", SeekHold = "hold", SeekSwipe = "swipe" } do
        self.ges_events[name] = { GestureRange:new{ ges = ges, range = range } }
    end
end

function SeekBar:getSize() return Geom:new{ w = self.width, h = self.height } end
function SeekBar:resetLayout() end

-- The line stays clear of the screen's corners, and on a wide screen it is not longer than an arm of the thumb.
function SeekBar:line()
    local w = math.max(1, math.min(self.width - 2 * math.min(dp(28), math.floor(self.width / 12)), dp(520)))
    return math.floor((self.width - w) / 2), w
end

function SeekBar:place()
    local page, pages = self.get()
    if not pages or pages <= 1 then return nil, pages end
    return page, pages
end

function SeekBar:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local page, pages = self:place()
    if not page then
        if self.empty and (pages or 0) < 1 then
            local t = TextWidget:new{ text = self.empty, face = Font:getFace("infofont", 15), fgcolor = Blitbuffer.COLOR_DARK_GRAY }
            t:paintTo(bb, x + math.floor((self.width - t:getSize().w) / 2), y + math.floor((self.height - t:getSize().h) / 2))
            t:free()
        end
        return
    end
    local held = self.at ~= nil
    local lx, lw = self:line()
    local part = self.part and self.part() or 1 / pages
    local at = self.where and self.where() or (page - 1) / pages
    if held then at = math.max(0, math.min(1 - part, self.at - part / 2)) end
    local mx, mw = SeekBar.mark(lw, at, part, dp(20))
    if require("ui/bidi").mirroredUILayout() then mx = lw - mx - mw end
    local thick = dp(held and 5 or 2)
    local ly = y + math.floor(self.height * 0.62)
    local function bar(bx, bw, h, color)
        bb:paintRoundedRect(math.floor(x + lx + bx), math.floor(ly - h / 2), math.max(1, math.floor(bw)), h, color, math.floor(h / 2))
    end
    bar(0, lw, dp(2), Blitbuffer.gray(0.16))
    bar(mx, mw, thick, Blitbuffer.gray(held and 0.75 or 0.42))
    if held then -- the page, just above the finger's place
        local t = TextWidget:new{ text = ("%d / %d"):format(page, pages), face = Font:getFace("infofont", 14) }
        local tw = t:getSize().w
        local ty = math.min(y, ly - dp(4) - t:getSize().h)
        t:paintTo(bb, math.floor(math.max(x + dp(4), math.min(x + self.width - tw - dp(4), x + lx + mx + mw / 2 - tw / 2))), ty)
        t:free()
    end
end

function SeekBar:redraw()
    UIManager:setDirty(self.show_parent or "all", function() return "fast", self.dimen end)
end

function SeekBar:follow(ges, last)
    local _, pages = self:place()
    if not pages or pages <= 1 then return false end
    local lx, lw = self:line()
    local at = math.max(0, math.min(1, (ges.pos.x - self.dimen.x - lx) / lw))
    if require("ui/bidi").mirroredUILayout() then at = 1 - at end
    self.at = not last and at or nil
    if self.exact then
        self.exact(at)
    else
        local page = SeekBar.pageAt(at, pages)
        -- e-ink: the list moves once, when the finger leaves
        if page ~= self.get() and (last or not Device:hasEinkScreen()) then self.go(page) end
    end
    self:redraw()
    return true
end

function SeekBar:onSeekTap(_, ges) return self:follow(ges, true) end
function SeekBar:onSeekPan(_, ges) return self:follow(ges) end
SeekBar.onSeekHoldPan = SeekBar.onSeekPan
SeekBar.onSeekPanRelease = SeekBar.onSeekTap
function SeekBar:onSeekHoldRelease(_, ges) if self.at then return self:follow(ges, true) end return true end
-- a quick drag along the line is a drag, not the turning of a page
function SeekBar:onSeekSwipe(_, ges)
    if not self.at then return false end
    return self:follow({ pos = ges.end_pos or ges.pos }, true)
end
function SeekBar:onSeekHold()
    if self.hold then self.hold() return true end
    return false
end

-- A drag that ends beside the line ends too: gestures that belong to a drag that began here are taken wherever they are.
function SeekBar:handleEvent(event)
    local ges = self.at and event.handler == "onGesture" and event.args[1]
    if ges then
        if ges.ges == "pan" or ges.ges == "hold_pan" then return self:follow(ges) end
        if ges.ges == "pan_release" or ges.ges == "hold_release" then return self:follow(ges, true) end
        if ges.ges == "swipe" then return self:onSeekSwipe(nil, ges) end
    end
    return InputContainer.handleEvent(self, event)
end

--- Any widget with pages: a swipe to the left or right turns them, as in a book.
function SeekBar.pages(widget, get, go)
    local size = widget:getSize()
    local w = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = size.w, h = size.h }, widget }
    w.ges_events = { TurnPage = { GestureRange:new{ ges = "swipe", range = function() return w.dimen end } } }
    function w:onTurnPage(_, ges)
        local way = require("ui/bidi").flipDirectionIfMirroredUILayout(ges.direction)
        local page, pages = get()
        local to = way == "west" and page + 1 or way == "east" and page - 1
        if not to then return false end
        if to < 1 or to > pages then
            local Motion = package.loaded["apps/kos/ui/motion"]
            if Motion then Motion.nudge(self.dimen, way == "west" and -Motion.give() or Motion.give(), 0) end
        else
            go(to)
        end
        return true
    end
    return w
end

return SeekBar
