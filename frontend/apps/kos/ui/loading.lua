-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The one placeholder of UniOS, wherever something is being fetched or worked out again: what was there stays, but
faint, and soft bubbles in the opposite colour rise and sink behind it.

    local done = Loading.start(widget)      -- a widget on the screen, with its dimen
    …
    done()                                  -- the widget paints itself again, with its new content

On e-ink it is one still picture. The web programs have the same as U.load(element, promise).
]]

local Style = require("apps/kos/winstyle")

local Loading = {}

local OLD = 0.38 -- how much of the old content is still seen
local COUNT = 9

--- Where bubble i of a box w × h is after `t` seconds: x, y of its middle and its radius. Plain numbers.
function Loading.bubble(i, t, w, h)
    local function pick(k) return (math.sin(i * 12.9898 + k * 78.233) * 43758.5453) % 1 end -- the same for every i
    local r = math.max(20, math.min(160, h * (0.25 + pick(1) * 0.45)))
    local turn = (t / (3 + pick(2) * 4) + pick(3)) % 1
    local up = turn < 0.5 and turn * 2 or 2 - turn * 2
    return (pick(4) * 1.1 - 0.05) * w, h + r - up * (h + r), r
end

local sprites = {}
--- A soft round spot, made once for each size: strong in the middle, nothing at the edge. Only a small one is made point by point (in a
-- corridor on Android Lua is interpreted, there a large one took seconds); C makes it larger.
local function sprite(r)
    r = math.max(8, math.floor(r / 8 + 0.5) * 8)
    local c = Style.color(Style.palette(Style.dark()).opposite)
    local key = table.concat({ r, c.r, c.g, c.b }, ":")
    if not sprites[key] then
        local Blitbuffer = require("ffi/blitbuffer")
        local n = math.min(r, 16)
        local bb = Blitbuffer.new(2 * n, 2 * n, Blitbuffer.TYPE_BBRGB32)
        for y = 0, 2 * n - 1 do
            for x = 0, 2 * n - 1 do
                local d = ((x + 0.5 - n) ^ 2 + (y + 0.5 - n) ^ 2) / (n * n)
                local a = d < 1 and 0.7 * (1 - d) ^ 2 or 0
                bb:setPixel(x, y, Blitbuffer.ColorRGB32(c.r, c.g, c.b, math.floor(a * 255 + 0.5)))
            end
        end
        sprites[key] = n == r and bb or require("ui/renderimage"):scaleBlitBuffer(bb, 2 * r, 2 * r)
    end
    return sprites[key], r
end

--- Covers `widget` until the function it returns is called.
-- o.parent: the window to paint again, when the widget has no show_parent. o.old: how much of the old content is seen.
function Loading.start(widget, o)
    o = o or {}
    local Blitbuffer = require("ffi/blitbuffer")
    local UIManager = require("ui/uimanager")
    local d = widget.dimen and widget.dimen.w > 0 and widget.dimen or widget:getSize()
    local window, seen = o.parent or widget.show_parent or widget, o.old or OLD
    if not (d and d.w > 0 and d.h > 0) or widget._loading then return widget._loading or function() end end
    local paint, old, still, frame = widget.paintTo, nil, not require("apps/kos/ui/motion").enabled(), Blitbuffer.new(d.w, d.h, Blitbuffer.TYPE_BBRGB32)
    local over = false
    local t = 0
    function widget.paintTo(self, bb, x, y)
        local w, h = frame:getWidth(), frame:getHeight()
        if not old then
            paint(self, bb, x, y)
            old = Blitbuffer.new(w, h, Blitbuffer.TYPE_BBRGB32)
            old:blitFrom(bb, 0, 0, x, y, w, h)
        end
        if self.dimen then self.dimen.x, self.dimen.y = x, y end
        frame:paintRectRGB32(0, 0, w, h, Style.color(Style.palette(Style.dark()).card))
        for i = 1, COUNT do
            local cx, cy, r = Loading.bubble(i, t, w, h)
            local spot, size = sprite(r)
            frame:alphablitFrom(spot, math.floor(cx - size), math.floor(cy - size), 0, 0, 2 * size, 2 * size)
        end
        frame:addblitFrom(old, 0, 0, 0, 0, w, h, seen)
        bb:blitFrom(frame, x, y, 0, 0, w, h)
    end
    local function tick()
        if over then return end
        local Seen = require("apps/kos/ui/seen")
        if not Seen.now(window) then return Seen.wait(window, tick) end
        t = t + 0.1
        UIManager:setDirty(window, "ui", widget.dimen)
        UIManager:scheduleIn(0.1, tick)
    end
    UIManager:setDirty(window, "ui", d)
    if not still then UIManager:scheduleIn(0.1, tick) end
    widget._loading = function()
        if over then return end
        over = true
        UIManager:unschedule(tick)
        require("apps/kos/ui/seen").forget(tick)
        widget.paintTo, widget._loading = paint, nil
        if old then old:free() end
        frame:free()
        UIManager:setDirty(window, "ui", widget.dimen)
    end
    return widget._loading
end

return Loading
