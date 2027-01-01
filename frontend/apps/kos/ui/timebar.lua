-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The one control for time: before is above, after is below, as a formula is read (functions/timeBar.function).

masih, 2026-12-30: "from top to bottom, this is the only direction"; wherever time is set or changed in UniOS there is one control for
it, upright, near the lower right corner where the fingers reach, and the user can put it at any other height, at the right or the left.

Nothing lies under it: the page keeps a strip free for it, TimeBar.beside(width).

A drag along it goes through time; the further beside the line the finger is, the finer. A tap goes to that moment. Held still first, it comes
along with the finger and stays where it is left (setting kos_time_place, for every program). The seek bar (ui/seekbar.lua) is for places in a
list, not for time.

    TimeBar:new{
        width = w, height = h,                            -- of the page it lies on
        now = function() return t end,
        length = function() return seconds or frames end, -- asked at every painting; 0: nothing to go through, nothing is drawn
        go = function(t, last) end,                       -- while the finger moves, and once with last = true when it leaves
        whole = true,                                     -- optional: only whole numbers, such as frames
        name = function(t) return text end,               -- optional: how a moment is written, in the knob and at the ends ("1:05")
        put = function() end,                             -- optional: it was put somewhere else
        room = { x =, y =, w =, h = },                    -- optional: the part of the page where it may stand
        endless = true,                                   -- optional: time has no last frame, `length` is only what is known up to now, and `go` may be
                                                          -- asked for any frame after it
    }

Without an end (masih, 2026-12-31: a last frame would be an artificial limit) the bar stands still and works like a scroll bar: its ends say the
least and the most, the thumb is one page (a frame for every pixel of the bar) and gets smaller as the whole grows. Inside what is known a pixel is
whole / length of the bar; past it the whole grows along, t = whole * e ^ (d / length of the bar), so only the user's strokes are the limit. A tap
goes one page on or back. A film, a piece of music and a text that burns keep their real end.

TimeBar.History goes back in what can only go forward, such as a simulation.
]]

local Quantum = require("apps/kos/ui/quantum")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")

local TimeBar = InputContainer:extend{
    ROWS = 6, -- quanta it is high, where there is room
}

local function dp(n) return Quantum.scale(n) end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

---------------------------------------------------------------- pure

--- Where it stands: place = shares of the free room, { 1, 1 } is the lower right end. All of it is whole quanta high.
function TimeBar.rect(room, place, q, rows)
    local h = math.min(rows, math.floor(room.h / q)) * q
    return { x = math.floor(room.x + clamp(place[1], 0, 1) * (room.w - q) + 0.5),
        y = math.floor(room.y + clamp(place[2], 0, 1) * (room.h - h) + 0.5), w = q, h = h }
end

--- The place of a bar whose left upper corner is at x, y.
function TimeBar.placeAt(room, x, y, w, h)
    return { room.w > w and clamp((x - room.x) / (room.w - w), 0, 1) or 0, room.h > h and clamp((y - room.y) / (room.h - h), 0, 1) or 0 }
end

--- The time after the finger went `dy` down on a line of `long`; beside = how far it is from the line, in units of 60 dp.
function TimeBar.move(t, dy, long, length, beside)
    return clamp(t + dy / long * length / (beside > 1 and 1 + 3 * beside or 1), 0, length)
end

--- Time without an end: the frame after a stroke of `d` pixels. The same stroke back leads back, one long stroke is as many short ones.
function TimeBar.stroke(t, d, long, known, page, beside)
    local T = math.max(known, page)
    d = d / long / (beside > 1 and 1 + 3 * beside or 1)
    local a = t > T and math.log(t / T) + d or t / T + d - 1 -- how far past what is known, in lengths of the bar
    return a > 0 and math.min(T * math.exp(a), 1.7e308) or math.max(0, T + a * T)
end

--- A number of any size in at most five signs: 980, 12k, 3.4M, 7e20
function TimeBar.short(n)
    if n < 9999.5 then return ("%d"):format(n + 0.5) end
    local e = math.floor(math.log(n) / math.log(1000))
    if e > 4 then return (("%.0e"):format(n):gsub("e%+0*", "e")) end
    return ((n / 1000 ^ e < 9.95 and "%.1f" or "%.0f"):format(n / 1000 ^ e):gsub("%.0$", "")) .. ("kMGT"):sub(e, e)
end

---------------------------------------------------------------- the past of a simulation

local History = {}
History.__index = History
TimeBar.History = History

local MOST, VALUES = 240, 400000 -- states that are kept, and numbers in all of them

--- o.keep(sim) → data (nil: can't be kept), o.back(data) → a simulation in that state, o.advance(sim).
-- The whole past fits: when it gets too much, every second state is dropped, and what lies between two is computed again.
function History.new(o, sim)
    return setmetatable({ o = o, k = 0, last = 0, every = 1, states = { [0] = o.keep(sim) } }, History)
end

local function size(v)
    if type(v) ~= "table" then return 1 end
    local n = 0
    for _k, x in pairs(v) do n = n + size(x) end
    return n
end

--- After each frame. What came after this moment before is another future now.
function History:seen(sim)
    if not self.states[0] then return end
    self.k = self.k + 1
    for k = self.last, self.k, -1 do self.states[k] = nil end
    self.last = self.k
    if self.k % self.every ~= 0 then return end
    self.states[self.k] = self.o.keep(sim)
    self.most = self.most or clamp(math.floor(VALUES / size(self.states[self.k])), 8, MOST)
    if self.k / self.every >= self.most then
        self.every = self.every * 2
        for k in pairs(self.states) do if k % self.every ~= 0 then self.states[k] = nil end end
    end
end

--- One frame on. What is known after it stays known.
function History:next(sim)
    self.o.advance(sim)
    if self.k < self.last then self.k = self.k + 1 else self:seen(sim) end
end

--- The simulation in the last known state before frame k, from which `next` leads there; `sim`, the present one, when it is nearer.
function History:before(k, sim)
    local from = math.floor(math.min(k, self.last) / self.every) * self.every
    while from > 0 and not self.states[from] do from = from - self.every end
    if sim and self.k <= k and self.k >= from then return sim end
    self.k = from
    return self.o.back(self.states[from])
end

--- The simulation as it was in frame k.
function History:at(k)
    k = clamp(math.floor(k + 0.5), 0, self.last)
    local sim = self:before(k)
    while self.k < k do self:next(sim) end
    return sim
end

---------------------------------------------------------------- the control

--- It has a strip of its own, one quantum wide, at the left or the right side: nothing else is painted there (masih, 2026-12-31, 13:34).
function TimeBar.side(place) return { place[1] < 0.5 and 0 or 1, place[2] } end

--- Where the strip begins on a page that has the margin of a window: a column of the grid, as the icons above and below it.
function TimeBar.strip(width)
    local q, inset = Quantum.rows(1), require("apps/kos/ui/grid").inset()
    return TimeBar.place()[1] == 0 and -inset or math.floor((width + 2 * inset) / q) * q - q - inset, q
end

--- What stands beside the strip: how far from the left it begins, and how wide it is.
function TimeBar.beside(width)
    local x, q = TimeBar.strip(width)
    if x > 0 then return 0, x end
    return x + q, width - x - q
end

function TimeBar.place()
    local kept = G_reader_settings and G_reader_settings:readSetting("kos_time_place")
    if type(kept) == "table" and tonumber(kept[1]) and tonumber(kept[2]) then return TimeBar.side(kept) end
    return { require("apps/kos/ui/focus").hand() == "left" and 0 or 1, 1 }
end

function TimeBar:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
end

function TimeBar:getSize() return Geom:new{ w = self.width, h = self.height } end
function TimeBar:resetLayout() end

--- On the page: where the finger can hit it, or nil when there is nothing to go through or no room.
function TimeBar:rectNow()
    local q = Quantum.rows(1)
    local room = self.room or { x = 0, y = 0, w = self.width, h = self.height }
    if not self.endless and (self.length() or 0) <= 0 or room.h < 2 * q or room.w < 2 * q then return end
    local r = TimeBar.rect(room, self.moving or TimeBar.place(), q, TimeBar.ROWS)
    if not self.moving then r.x = room.x + TimeBar.strip(room.w) end
    return r, room, q
end

local function line(r, q) -- the least and the most stand above and below it
    local off = math.floor(q / 2)
    return r.y + off, r.h - 2 * off
end

--- Pure: the thumb of a time without an end: how far below the upper end of the line it begins, and how long it is.
function TimeBar.thumb(t, whole, long, least)
    local h = math.min(long, math.max(least, long * long / (long + whole)))
    return (long - h) * (whole > 0 and t / whole or 0), h
end

local function words(text, size, bold) return TextWidget:new{ text = text, face = Font:getFace("infofont", size), bold = bold } end

--- A number for the bar: all its digits up to five, and always inside the strip.
function TimeBar:figure(n, q, bold)
    local text = self.name and self.name(n) or n < 99999.5 and ("%d"):format(n + 0.5) or TimeBar.short(n)
    for size = 14, 7, -1 do
        local label = words(text, size, bold)
        if label:getSize().w <= q or size == 7 then return label end
        label:free()
    end
end

-- the least and the most, but never what the thumb says already
function TimeBar:ends(bb, mid, y, r, q, whole, now)
    for i, n in ipairs{ 0, whole } do
        if math.floor(n + 0.5) == math.floor(now + 0.5) or self.name and self.name(n) == self.name(now) then goto next end
        local label = self:figure(n, q)
        local s = label:getSize()
        label:paintTo(bb, math.floor(mid - s.w / 2), i == 1 and y + r.y + math.floor((q / 2 - s.h) / 2) or y + r.y + r.h - math.floor((q / 2 + s.h) / 2))
        label:free()
        ::next::
    end
end

function TimeBar:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local r, room, q = self:rectNow()
    if not r then return end
    local length = self.length()
    local t = self.at or self.now()
    local top, long = line(r, q)
    local mid = x + r.x + math.floor(q / 2)
    if self.endless then length = math.max(length, t) end
    local at, thumb = TimeBar.thumb(t, self.endless and length or math.max(length, t), self.endless and long or 0, q / 2)
    if not self.endless then at = clamp(t / length, 0, 1) * (long - thumb) end
    at, thumb = y + top + math.floor(at + 0.5), math.floor(thumb + 0.5)
    self:ends(bb, mid, y, r, q, length, t)
    local function bar(from, to, thick, color)
        if to > from then bb:paintRoundedRect(mid - math.floor(thick / 2), from, thick, to - from, color, math.floor(thick / 2)) end
    end
    local held = self.at ~= nil or self.moving ~= nil
    -- The number is the knob (masih, 2027-01-01): it stands in the middle of the thumb and nowhere else. Under a finger nobody could read it: then it
    -- is beside the finger, and only there.
    local label = not self.at and self:figure(t, q, true)
    local free = label and math.ceil(label:getSize().h / 2) or 0
    local middle = at + math.floor(thumb / 2)
    local function open(from, to, thick, color) -- what lies beside the number
        bar(from, math.min(to, middle - free), thick, color)
        bar(math.max(from, middle + free), to, thick, color)
    end
    open(y + top, y + top + long, dp(held and 3 or 2), Blitbuffer.gray(self.moving and 0.75 or 0.25))
    if not self.endless then open(y + top, middle, dp(held and 5 or 3), Blitbuffer.gray(held and 0.75 or 0.5)) end
    if self.endless or self.at then open(at, at + thumb, dp(held and 8 or 6), Blitbuffer.gray(held and 1 or 0.75)) end
    if label then
        local size = label:getSize()
        self.knob = { x = math.floor(mid - size.w / 2), y = middle - math.floor(size.h / 2), w = size.w, h = size.h, text = label.text }
        label:paintTo(bb, self.knob.x, self.knob.y)
        label:free()
    end
    at = middle
    if self.at then -- the moment, on the side where the finger is not
        local text = self.name and self.name(t) or (t < 1e15 and "%d" or "%.3e"):format(t)
        label = words(text, 16, true)
        local s = label:getSize()
        local lx = r.x + q / 2 > room.x + room.w / 2 and x + r.x - s.w - dp(8) or x + r.x + q + dp(8)
        local ly = clamp(at - math.floor(s.h / 2), y, y + self.height - s.h)
        bb:paintRect(math.floor(lx) - dp(4), ly, s.w + dp(8), s.h, Blitbuffer.COLOR_WHITE) -- the words of the page don't shine through
        label:paintTo(bb, math.floor(lx), ly)
        label:free()
    end
end

function TimeBar:redraw()
    UIManager:setDirty(self.show_parent or "all", function() return "fast", self.dimen end)
end

function TimeBar:set(t, last)
    if self.whole then t = math.floor(t + 0.5) end
    self.at = not last and t or nil
    if last or not Device:hasEinkScreen() and t ~= self.told then self.go(t, last) end -- e-ink: once, when the finger leaves
    self.told = not last and t or nil
    self:redraw()
end

function TimeBar:onGesture(ges)
    local r, room, q = self:rectNow()
    if not r or not ges.pos then return end
    local px, py = ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y
    local top, long = line(r, q)
    local length, kind = self.length(), ges.ges
    local beside = math.abs(px - r.x - q / 2) / dp(60)
    if self.moving then
        if kind == "hold_pan" or kind == "pan" then
            self.moving = TimeBar.placeAt(room, px - self.grip.x, py - self.grip.y, r.w, r.h)
        elseif kind == "hold_release" or kind == "pan_release" or kind == "swipe" then
            self.moving = TimeBar.side(self.moving) -- at the side it is nearer to
            G_reader_settings:saveSetting("kos_time_place", self.moving)
            require("apps/kos/theme").publish() -- films and web pages follow
            self.moving = nil
            if self.put then self.put() end
        end
        self:redraw()
        return true
    end
    if self.at then
        if kind == "pan" or kind == "hold_pan" then
            self.raw = self.endless and TimeBar.stroke(self.raw, py - self.y, long, self.known, long, beside) or TimeBar.move(self.raw, py - self.y, long - q / 2, length, beside)
            self.y = py
            self:set(self.raw)
        elseif kind == "pan_release" or kind == "hold_release" or kind == "swipe" then
            self:set(self.raw, true)
        end
        return true
    end
    local from = ges.start_pos and { x = ges.start_pos.x - self.dimen.x, y = ges.start_pos.y - self.dimen.y } or { x = px, y = py }
    if from.x < r.x or from.x >= r.x + r.w or from.y < r.y or from.y >= r.y + r.h then return end
    local function moment(at)
        if not self.endless then return clamp((at - top - q / 4) / (long - q / 2), 0, 1) * length end
        local now = self.now()
        local from_, h = TimeBar.thumb(now, math.max(length, now), long, q / 2)
        return math.max(0, now + (at < top + from_ + h / 2 and -long or long)) -- one page
    end
    if kind == "touch" then
        return true
    elseif kind == "tap" then
        self:set(moment(py), true)
        return true
    elseif kind == "pan" then -- the moment under the finger, and from there on with it
        self.known, self.y = length, py -- what is known now measures the whole stroke
        self.raw = self.endless and TimeBar.stroke(self.now(), py - from.y, long, length, long, beside) or TimeBar.move(moment(from.y), py - from.y, long - q / 2, length, beside)
        self:set(self.raw)
        return true
    elseif kind == "swipe" then -- a drag that was too quick to be followed
        local to = (ges.end_pos or ges.pos).y - self.dimen.y
        self:set(self.endless and TimeBar.stroke(self.now(), to - from.y, long, length, long, 0) or moment(to), true)
        return true
    elseif kind == "hold" then
        self.moving, self.grip = TimeBar.placeAt(room, r.x, r.y, r.w, r.h), { x = px - r.x, y = py - r.y }
        self:redraw()
        return true
    end
end

return TimeBar
