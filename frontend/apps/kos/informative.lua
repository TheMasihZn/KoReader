-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What only informs (ALM's card, a message, a short text) goes away when the user taps anywhere else (masih 2027-01-01),
also on the taskbar. A tap on the very place that opened it opens a new one in its stead at once.

    widget.informative   true, or a function(widget) -> true, or "again": a page; it goes only for a new one in its stead
    Informative.before(ges)    UIManager asks before it hands a touch on: closes what goes, returns it and whether the
                               tap is where it was opened. Else that tap did its work, unless a bar or a key lies there.
    Informative.shown(widget)  UIManager tells what opens, so that it remembers the touch that opened it
    Informative.area(r)        a control says how large it is: { x, y, w, h } on the screen; else half a quantum around
    Informative.left           what the touch that is being handed on has closed, or nil
    Informative.same(a, b, slop)   pure
What waits for an answer is not meant. Tested by tools/windowTests/aside.lua, tests/kos/informativetest.lua.
]]
local Informative = {}

local TOUCH = { tap = true, hold = true, double_tap = true }

local function inside(r, x, y)
    return r.x ~= nil and r.w ~= nil and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

--- Is the touch b = { ges, x, y } at the place that the earlier touch a = { ges, x, y, area } was at?
function Informative.same(a, b, slop)
    if not a or a.ges ~= b.ges then return false end
    if a.area then return inside(a.area, b.x, b.y) end
    return math.abs(a.x - b.x) <= slop and math.abs(a.y - b.y) <= slop
end

local function kind(w)
    local v = w.informative
    if type(v) == "function" then v = v(w) end
    return not (w.invisible or w.in_line) and v or nil
end

function Informative.area(r)
    local t = Informative.touch
    if t and r and inside(r, t.x, t.y) then t.area = { x = r.x, y = r.y, w = r.w, h = r.h } end
end

function Informative.shown(widget)
    if widget.informative then widget.opened_by = Informative.touch end
end

function Informative.before(ges)
    if not (ges and ges.pos and TOUCH[ges.ges]) then return end
    Informative.left = nil
    local touch = { ges = ges.ges, x = ges.pos.x, y = ges.pos.y }
    Informative.touch = touch
    if ges.ges ~= "tap" or require("ui/widget/container/inputcontainer")._onGesture then return end -- the second: touch input is switched off
    local UIManager = require("ui/uimanager")
    local stack = UIManager._window_stack
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        local v = kind(w)
        if v then
            local r = w.movable and w.movable.dimen or w.dimen
            if r and inside(r, touch.x, touch.y) then return end
            local again = Informative.same(w.opened_by, touch, require("apps/kos/winstyle").q(1) / 2)
            if v == "again" and not again then return end
            if w.onClose then w:onClose() else UIManager:close(w) end
            Informative.left = w
            return w, again
        elseif not (w.toast or w.is_keyboard) then
            return -- something else is in front
        end
    end
end

return Informative
