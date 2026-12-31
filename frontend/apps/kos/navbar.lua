-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Navigation bar, old Android style (4.x): a black bar along the bottom with two buttons only, Back and Home.
There is no Recents / Overview button: open windows are reached from Home (hold Home for the window switcher).

Black, because black lights no pixels: the lowest-energy way to keep a bar always on (information-display rule).
Icons are drawn with rectangles only (white on black), so they look the same on e-ink and on the Fold:

    Back   a left-pointing triangle outline  ◁
    Home   a house outline (4.x)             ⌂

    local NavBar = require("apps/kos/navbar")
    local bar = NavBar:new{ width = w, on_back = fn, on_home = fn, on_home_hold = fn }
    NavBar.height()                   -- bar height for this screen (48 dp)
    NavBar.enabled()                  -- setting kos_navbar (default on)

While the Windows look is on (setting kos_win_look, apps/kos/winstyle.lua) the bar is the Windows taskbar
(apps/kos/wintaskbar.lua) instead: same height() and new{}, so windows don't need to know.

Settings: kos_navbar (on/off), kos_navbar_style ("dark" default, "light" = black icons on white with a top line).
The shapes are plain functions (NavBar.backSpans, NavBar.homeRects) so they can be tested without a screen.
]]

local Quantum = require("apps/kos/ui/quantum")
local NavBar = {}

---------------------------------------------------------------- shapes (pure)

--- Rows of a left-pointing triangle outline in a size×size box: { {y, x1, x2}, ... } spans to fill.
-- The outline is `thick` pixels: each row fills the outer span minus the inner one.
function NavBar.backSpans(size, thick)
    thick = math.max(1, thick or math.floor(size / 10))
    local spans = {}
    local half = size / 2
    for y = 0, size - 1 do
        -- outer triangle: tip at (0, half), base x = size-1 from y=0 to y=size-1
        local dy = math.abs(y + 0.5 - half)
        local x1 = math.floor(dy * (size - 1) / half)
        local x2 = size - 1
        if x1 <= x2 then
            local inner_top = thick * 1.6
            local idy = math.abs(y + 0.5 - half)
            local inside = (y >= inner_top) and (y <= size - 1 - inner_top)
            if not inside then
                spans[#spans + 1] = { y, x1, x2 }
            else
                local ix1 = math.floor(idy * (size - 1) / half + thick * 2.2)
                local ix2 = x2 - thick
                if ix1 > ix2 then
                    spans[#spans + 1] = { y, x1, x2 }
                else
                    spans[#spans + 1] = { y, x1, math.min(x2, ix1 - 1) }
                    spans[#spans + 1] = { y, ix2 + 1, x2 }
                end
            end
        end
    end
    return spans
end

--- Rectangles of a house outline in a size×size box: { {x, y, w, h}, ... }.
function NavBar.homeRects(size, thick)
    thick = math.max(1, thick or math.floor(size / 10))
    local rects = {}
    local roof_h = math.floor(size * 0.45)
    local half = size / 2
    -- roof: two slanted lines drawn row by row
    for y = 0, roof_h - 1 do
        local off = math.floor((roof_h - y) * half / roof_h)
        rects[#rects + 1] = { off, y, thick, 1 }
        rects[#rects + 1] = { size - off - thick, y, thick, 1 }
    end
    -- walls and floor
    local wall_x1 = math.floor(size * 0.15)
    local wall_x2 = size - wall_x1 -- mirror of the left wall, so rounding never makes it lopsided
    rects[#rects + 1] = { wall_x1, roof_h, thick, size - roof_h }
    rects[#rects + 1] = { wall_x2 - thick, roof_h, thick, size - roof_h }
    rects[#rects + 1] = { wall_x1, size - thick, wall_x2 - wall_x1, thick }
    -- door
    local door_w = math.floor(size * 0.2)
    if (size - door_w) % 2 == 1 then door_w = door_w + 1 end
    rects[#rects + 1] = { (size - door_w) / 2, math.floor(size * 0.65), door_w, size - math.floor(size * 0.65) }
    return rects
end

--- Page dots for a launcher: current page filled. NavBar.dots(2, 4) -> "○ ● ○ ○"
function NavBar.dots(page, pages)
    local t = {}
    for i = 1, pages do t[i] = (i == page) and "●" or "○" end
    return table.concat(t, " ")
end

---------------------------------------------------------------- widget (device)

--- Do windows draw a bar of their own?
function NavBar.enabled()
    if G_reader_settings and not G_reader_settings:nilOrTrue("kos_navbar") then return false end
    local Taskbar = package.loaded["apps/kos/wintaskbar"]
    return not (Taskbar and Taskbar.hosted) -- one taskbar for the whole screen: windows need none
end

--- The Windows taskbar when that look is on, else nil.
local function taskbar()
    local ok, Taskbar = pcall(require, "apps/kos/wintaskbar")
    if ok and Taskbar.enabled() then return Taskbar end
end

function NavBar.height()
    local Taskbar = taskbar()
    if Taskbar then return Taskbar.heightInWindow() end
    local Screen = require("device").screen
    return Quantum.rows(1)
end

function NavBar:new(o)
    local Taskbar = taskbar()
    if Taskbar then return Taskbar:new(o) end
    local Blitbuffer = require("ffi/blitbuffer")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local Screen = require("device").screen

    local light = G_reader_settings and G_reader_settings:readSetting("kos_navbar_style") == "light"
    local back_col = light and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
    local fore_col = light and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE
    local h = NavBar.height()
    local icon = math.floor(h * 0.45)

    local Bar = InputContainer:extend{}
    function Bar:getSize() return self.dimen end
    function Bar:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local w = self.dimen.w
        bb:paintRect(x, y, w, h, back_col)
        if light then bb:paintRect(x, y, w, Quantum.scale(1), fore_col) end
        -- 4.x layout: Back at one third, Home in the middle (the Recents slot stays empty)
        local bx = x + math.floor(w / 4 - icon / 2)
        local hx = x + math.floor(w / 2 - icon / 2)
        local iy = y + math.floor((h - icon) / 2)
        for _, s in ipairs(NavBar.backSpans(icon)) do
            bb:paintRect(bx + s[2], iy + s[1], s[3] - s[2] + 1, 1, fore_col)
        end
        for _, r in ipairs(NavBar.homeRects(icon)) do
            bb:paintRect(hx + r[1], iy + r[2], r[3], r[4], fore_col)
        end
    end
    function Bar:which(ges)
        if not ges or not ges.pos then return nil end
        return (ges.pos.x - self.dimen.x) < self.dimen.w * 3 / 8 and "back" or
            ((ges.pos.x - self.dimen.x) < self.dimen.w * 5 / 8 and "home" or nil)
    end
    function Bar:onNavTap(_, ges)
        local which = self:which(ges)
        if which == "back" and self.on_back then self.on_back() return true end
        if which == "home" and self.on_home then self.on_home() return true end
        return true -- the empty Recents slot swallows the tap
    end
    function Bar:onNavHold(_, ges)
        if self:which(ges) == "home" and self.on_home_hold then self.on_home_hold() end
        return true
    end

    local bar = Bar:new{
        dimen = Geom:new{ x = 0, y = 0, w = o.width, h = h },
        on_back = o.on_back, on_home = o.on_home, on_home_hold = o.on_home_hold,
    }
    bar.ges_events = {
        NavTap = { GestureRange:new{ ges = "tap", range = function() return bar.dimen end } },
        NavHold = { GestureRange:new{ ges = "hold", range = function() return bar.dimen end } },
    }
    return bar
end

return NavBar
