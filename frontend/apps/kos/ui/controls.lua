-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS's controls. A program describes its values (apps/kos/ui/values.lua says how) and never draws a control itself.

    local panel = Controls.new{
        width = 600, height = 300,                 -- height: the most it may take; it takes less when it can
        specs = { { key = "g", name = "Gravity", unit = "m/s²", presets = Controls.GRAVITY }, … },
        state = cfg,                               -- the table that holds the values, by key
        changed = function(key, value) end,        -- after every change, also while the finger moves
        show_parent = window,
    }
    panel:getSize().h                              -- what it takes
    panel:setWidth(w, h)                           -- after a resize; the panel object can be used again in a new layout

A number is ordinary text, only bold: a tap edits it in place, with a small number pad inside the panel, so no
keyboard covers anything. Dragging and then holding still makes the steps ten times finer, up to three times.
]]

local Motion = require("apps/kos/ui/motion")
local Style = require("apps/kos/winstyle")
local Theme = require("apps/kos/theme")
local Values = require("apps/kos/ui/values")
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local Controls = {}

Controls.GRAVITY = {
    { _("Earth"), 9.81 }, { _("Moon"), 1.62 }, { _("Mars"), 3.71 }, { _("Jupiter"), 24.79 }, { _("Sun"), 274 },
    { _("Neutron star"), 2e12 }, { _("Black hole, 10 suns"), 1.52e12 }, { _("Black hole, Sagittarius A*"), 3.54e6 },
}

local REST, REST_AGAIN = 0.5, 0.7 -- seconds without movement until the steps get finer
local SIZE = 14 -- of all text
local SIGN, INDEX = 22, 13 -- of a sign with an index, φ with /s: so large that the index is seen to be one (masih, 2027-01-01)

---------------------------------------------------------------- shapes with smooth edges

local function shape(p, x0, y0, x1, y1, rgb, cover)
    local Blitbuffer = require("ffi/blitbuffer")
    local bb, c = p.bb, Style.color(rgb)
    local r, g, b = c:getR(), c:getG(), c:getB()
    x0, y0 = math.max(0, math.floor(p.x + x0)), math.max(0, math.floor(p.y + y0))
    x1, y1 = math.min(bb:getWidth() - 1, math.ceil(p.x + x1)), math.min(bb:getHeight() - 1, math.ceil(p.y + y1))
    Style.pixels(bb, function()
        for y = y0, y1 do
            for x = x0, x1 do
                local a = cover(x + 0.5 - p.x, y + 0.5 - p.y)
                if a > 0 then bb:setPixelBlend(x, y, Blitbuffer.ColorRGB32(r, g, b, a >= 1 and 0xFF or math.floor(a * 255))) end
            end
        end
    end)
end

local function line(p, ax, ay, bx, by, w, rgb)
    local dx, dy = bx - ax, by - ay
    local len2 = math.max(1e-9, dx * dx + dy * dy)
    shape(p, math.min(ax, bx) - w, math.min(ay, by) - w, math.max(ax, bx) + w, math.max(ay, by) + w, rgb, function(x, y)
        local t = math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / len2))
        local ex, ey = x - ax - t * dx, y - ay - t * dy
        return w / 2 + 0.5 - math.sqrt(ex * ex + ey * ey)
    end)
end

local function disc(p, cx, cy, r, rgb)
    shape(p, cx - r - 1, cy - r - 1, cx + r + 1, cy + r + 1, rgb, function(x, y)
        return r + 0.5 - math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
    end)
end

--- A ring, or the part of it from angle `from` over `sweep` degrees (both clockwise from the right).
local function ring(p, cx, cy, r, w, rgb, from, sweep)
    if sweep and sweep < 0 then from, sweep = from + sweep, -sweep end
    shape(p, cx - r - w, cy - r - w, cx + r + w, cy + r + w, rgb, function(x, y)
        local a = w / 2 + 0.5 - math.abs(math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2) - r)
        if a > 0 and sweep and (math.deg(math.atan2(y - cy, x - cx)) - from) % 360 > sweep then return 0 end
        return a
    end)
end

--- A filled triangle.
local function triangle(p, a, b, c, rgb)
    local pts = { a, b, c }
    if (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1]) < 0 then pts = { a, c, b } end
    shape(p, math.min(a[1], b[1], c[1]), math.min(a[2], b[2], c[2]), math.max(a[1], b[1], c[1]), math.max(a[2], b[2], c[2]), rgb,
        function(x, y)
            local d = 1
            for i = 1, 3 do
                local u, v = pts[i], pts[i % 3 + 1]
                local ex, ey = v[1] - u[1], v[2] - u[2]
                d = math.min(d, (ex * (y - u[2]) - ey * (x - u[1])) / math.sqrt(ex * ex + ey * ey) + 0.5)
            end
            return d
        end)
end

--- `rgb` seen through: 1 = as it is, 0 = gone into `ground`.
local function faded(rgb, ground, a)
    local out = {}
    for i = 1, 3 do out[i] = math.floor(ground[i] + (rgb[i] - ground[i]) * a + 0.5) end
    return out
end

---------------------------------------------------------------- the kinds

-- Each kind: size(panel, spec, room) → w, h;  draw(panel, p, c, x, y, w, h);  and what a finger does:
-- down(panel, c, x, y), move(panel, c, x, y, dx, dy), up(panel, c), tap(panel, c, x, y). x and y count from the
-- control's corner; c = { spec =, w =, h =, zoom = 0…3, … } lives as long as the panel.
local KIND = {}

-- between words of one line: a word never touches the next, whatever the padding is
local WORD = 8
local function dp(n) return Style.dp(n) end

local function fine(n) return Style.fine(n) end -- parts of a drawing

--- The number stands in the control itself, where the knob is, and is written nowhere else (masih, 2027-01-01). So a track has room for the
-- longest usual number with some of the line at both sides.
local function trackWidth(c, room) return math.max(dp(110), c.knob + dp(56), math.min(dp(180) + c.knob, room)) end

--- What the knob says, how wide the number is, and how wide with its unit.
local function number(panel, p, c)
    local text, s = c.edit or Values.fmt(panel:value(c)), c.spec
    local w = p:measure(text, { size = SIZE, bold = true })
    return text, w, w + c.unit_w
end

--- Writes it with its middle at mx, my. The keys and the finger find it there again.
local function knob(panel, p, c, mx, my, most)
    local text, tw, all = number(panel, p, c)
    local size, unit_w = SIZE, c.unit_w
    if most and all > most then
        size = math.max(9, math.floor(SIZE * most / all))
        tw = p:measure(text, { size = size, bold = true })
        unit_w = unit_w > 0 and p:measure(c.spec.unit, { size = size }) + 1 or 0
        all = tw + unit_w
    end
    local x, y = math.floor(mx - all / 2), math.floor(my - c.line / 2)
    p:text(text, x, y, tw + 2, p.c.text, { size = size, bold = true, middle = c.line })
    if unit_w > 0 then p:text(c.spec.unit, x + all - p:measure(c.spec.unit, { size = size }), y, unit_w + 2, p.c.text, { size = size, middle = c.line }) end
    if c.edit then p:rect(x, y + math.floor(c.line / 2) + dp(11), math.max(tw, dp(10)), math.max(1, dp(2)), p.c.accent) end
    c.value_x, c.value_y, c.value_w = x, y, tw
end

KIND.ruler = {
    knob = true,
    size = function(_, c, room) return trackWidth(c, room), Style.q(1) end,
    draw = function(panel, p, c, x, y, w, h)
        local s, v, col = c.spec, panel:value(c), p.c
        local _text, _tw, wide = number(panel, p, c)
        local free = wide / 2 + dp(6) -- nothing of the line here: the number is its knob
        local q, gap, mid = (s.step or 1) / 10 ^ c.zoom, dp(8), w / 2
        v = v + (c.past or 0) / gap * q -- past its end the line gives way
        local n = math.ceil(mid / gap)
        for i = math.ceil(v / q - n), math.floor(v / q + n) do
            local at = i * q
            if s.loop or (at >= s.min - q / 9 and at <= s.max + q / 9) then
                local dx = (i - v / q) * gap
                local a = math.min(1, (mid - math.abs(dx)) / (w * 0.22)) -- fades out at both ends: there is more
                local big = i % 10 == 0
                if a > 0 and math.abs(dx) > free then
                    local t = big and math.max(1, fine(2)) or math.max(1, fine(1))
                    p:rect(math.floor(x + mid + dx - t / 2), y + dp(10), t, dp(big and 13 or i % 5 == 0 and 9 or 6), faded(col.pill, col.card, a))
                    if big then
                        local text = Values.fmt(tonumber(("%.10f"):format(Values.inside(s, at))))
                        local tw = p:measure(text, { size = 10 })
                        if math.abs(dx) + tw / 2 < mid and math.abs(dx) - tw / 2 > free then
                            p:text(text, math.floor(x + mid + dx - tw / 2), y + dp(26), tw + 2, faded(col.text2, col.card, a), { size = 10 })
                        end
                    end
                end
            end
        end
        knob(panel, p, c, x + mid, y + h / 2)
    end,
    down = function(panel, c) c.raw, c.past = panel:value(c), 0 end,
    move = function(panel, c, _x, _y, dx)
        local s, one = c.spec, (c.spec.step or 1) / 10 ^ c.zoom / dp(8) -- the value of one pixel
        local free = c.raw - dx * one
        c.raw = Values.inside(s, free)
        if not s.loop and Motion.enabled() then -- `raw` stays where the finger is, the line follows on a rubber band
            c.past = Motion.rubber((free - c.raw) / one, c.w / 3)
            panel:set(c, Values.snap(s, c.raw, c.zoom))
            c.raw = free
            return
        end
        panel:set(c, Values.snap(s, c.raw, c.zoom))
    end,
    up = function(panel, c) panel:comeBack(c) end,
}

KIND.arrow = {
    knob = true,
    size = function(_, c, room) return trackWidth(c, room) + dp(16), Style.q(1) end,
    --- Where the line begins for the middle of the knob, and how long it is: the whole knob stays on it.
    line = function(c)
        local len = c.w - dp(16)
        return c.knob / 2, math.max(1, len - c.knob), len
    end,
    --- The part of the line that is shown: from decade a, over c.span decades.
    range = function(panel, c)
        local s = c.spec
        local lo, whole = math.log10(s.from), math.log10(s.to) - math.log10(s.from)
        local u = math.log10(math.max(panel:value(c), 1e-300))
        if not c.a or c.zoom == 0 and not c.held then
            c.span = whole
            c.a = u < lo and u - 0.2 or u > lo + whole and u - whole * 0.88 or lo
        end
        return u
    end,
    draw = function(panel, p, c, x, y, _w, h)
        local s, col = c.spec, p.c
        local u = KIND.arrow.range(panel, c)
        local from_x, long, len = KIND.arrow.line(c)
        local mid = y + math.floor(h / 2)
        local function X(d) return from_x + (d - c.a) / c.span * long end
        local _text, _tw, wide = number(panel, p, c)
        local tip = math.max(from_x, wide / 2, math.min(from_x + long, len - wide / 2, X(u)))
        local free = wide / 2 + dp(4)
        local function tick(v, text)
            local at = X(math.log10(v))
            if at < 0 or at > len or math.abs(at - tip) < free then return end
            p:rect(math.floor(x + at), mid - dp(text and 10 or 5), math.max(1, dp(1)), dp(text and 10 or 5), col.pill)
            if text then
                local tw = p:measure(text, { size = 10 })
                if math.abs(at - tip) < free + tw / 2 then return end
                p:text(text, math.floor(x + math.max(0, math.min(len - tw, at - tw / 2))), y + dp(26), tw + 2, col.text2, { size = 10 })
            end
        end
        if c.span >= 1 then
            local last = -dp(99)
            for d = math.floor(c.a), math.ceil(c.a + c.span) do
                local at = X(d)
                local named = at - last > dp(32)
                if named and at >= 0 then last = at end
                tick(10 ^ d, named and Values.fmt(10 ^ d) or nil)
                if c.span <= 4 then for m = 2, 9 do tick(m * 10 ^ d) end end
            end
        else
            local from, to = 10 ^ c.a, 10 ^ (c.a + c.span)
            local r = (to - from) / 4
            local unit = 10 ^ math.floor(math.log10(r))
            local q = 10 * unit
            for _i, k in ipairs{ 5, 2, 1 } do if k * unit >= r then q = k * unit end end
            for i = math.ceil(from / q), math.floor(to / q) do tick(i * q, ("%.5g"):format(i * q)) end
        end
        p:rect(x, mid - fine(1), math.max(0, math.floor(tip - free)), fine(3), col.accent)
        p:rect(math.floor(x + tip + free), mid, math.max(0, math.floor(len - tip - free)), math.max(1, dp(1)), col.pill)
        knob(panel, p, c, x + tip, y + h / 2)
        if not s.max then p:text("∞", x + len + dp(4), y, dp(14), col.text2, { size = 14, middle = h }) end
    end,
    down = function(panel, c, x) KIND.arrow.range(panel, c); c.held = true; KIND.arrow.move(panel, c, x) end,
    move = function(panel, c, x)
        local from_x, long, len = KIND.arrow.line(c)
        if x > len then c.a = c.a + c.span * 0.04 elseif x < dp(4) then c.a = c.a - c.span * 0.04 end -- beyond the end: the line moves on
        panel:set(c, Values.along(c.spec, c.a + math.max(0, math.min(1, (x - from_x) / long)) * c.span, c.zoom))
    end,
    finer = function(panel, c)
        local u = math.log10(panel:value(c))
        c.a, c.span = u - (u - c.a) / 8, c.span / 8
    end,
    up = function(_, c) c.held, c.a = nil, nil end,
}

KIND.dial = {
    knob = true,
    size = function() return dp(76), dp(76) end,
    draw = function(panel, p, c, x, y, w) -- the hand goes round the number
        local s, v, col = c.spec, panel:value(c), p.c
        local zero, dir, r = s.zero or -90, s.dir or 1, w / 2 - fine(2)
        local cx, cy = x + w / 2, y + w / 2
        local one = math.max(1, dp(1))
        ring(p, cx, cy, r, one * 1.4, col.pill)
        for a = 0, 345, 15 do
            local dx, dy, inner = math.cos(math.rad(a)), math.sin(math.rad(a)), r - fine(a % 45 == 0 and 6 or 3)
            line(p, cx + dx * r, cy + dy * r, cx + dx * inner, cy + dy * inner, one, col.pill)
        end
        local z, now = math.rad(zero), math.rad(zero + dir * v)
        line(p, cx + math.cos(z) * (r - fine(9)), cy + math.sin(z) * (r - fine(9)), cx + math.cos(z) * r, cy + math.sin(z) * r, fine(2), col.pill)
        ring(p, cx, cy, r, fine(3), col.accent, zero, dir * Values.turn({ full = s.full }, v))
        disc(p, cx + math.cos(now) * (r - fine(4)), cy + math.sin(now) * (r - fine(4)), fine(6), col.accent)
        knob(panel, p, c, cx, cy, 2 * (r - fine(10)))
    end,
    --- The angle of the finger, or nil too close to the middle to have one.
    angle = function(c, x, y)
        x, y = x - c.w / 2, y - c.h / 2
        if x * x + y * y > dp(9) ^ 2 then return math.deg(math.atan2(y, x)) end
    end,
    down = function(panel, c, x, y)
        c.last = nil
        KIND.dial.move(panel, c, x, y)
    end,
    move = function(panel, c, x, y)
        local s, at = c.spec, KIND.dial.angle(c, x, y)
        if not at then return end
        local dir = s.dir or 1
        if c.last then c.raw = c.raw + dir * ((at - c.last + 180) % 360 - 180) / 10 ^ c.zoom
        else c.raw = dir * (at - (s.zero or -90)) end
        c.last, c.raw = at, Values.turn(s, c.raw)
        local q = 10 ^ -c.zoom
        panel:set(c, tonumber(("%.6f"):format(math.floor(c.raw / q + 0.5) * q)))
    end,
}

KIND.switch = {
    size = function(panel, c) return fine(38) + Style.size(WORD) + panel:measure(c.spec.name), Style.q(1) end,
    draw = function(panel, p, c, x, y, _w, h)
        local on, col = panel:value(c), p.c
        local top, two = y + math.floor((h - fine(20)) / 2), math.max(1, fine(1.5))
        p:round(x, top, fine(38), fine(20), fine(10), on and col.accent or col.pill)
        if not on then p:round(x + two, top + two, fine(38) - 2 * two, fine(20) - 2 * two, fine(10) - two, col.card) end
        disc(p, x + fine(on and 28 or 10), top + fine(10), fine(6), on and col.card or col.pill)
        p:text(c.spec.name, x + fine(38) + Style.size(WORD), y, dp(400), col.text, { size = SIZE, middle = h })
    end,
    tap = function(panel, c) panel:set(c, not panel:value(c)) end,
}

--- The entries of a loop and the number of the chosen one.
local function entries(panel, c)
    local s, v, names, at = c.spec, panel:value(c), {}, nil
    for i, o in ipairs(s.options or s.presets) do
        names[i] = tostring(s.presets and o[1] or o)
        if (s.presets and o[2] or o) == v then at = i end
    end
    if not at then names[#names + 1] = _("My value"); at = #names end
    return names, at
end

KIND.loop = {
    size = function(panel, c)
        local s = c.spec
        local w = s.presets and panel:measure(_("My value")) or 0
        for _i, o in ipairs(s.options or s.presets) do w = math.max(w, panel:measure(tostring(s.presets and o[1] or o))) end
        return w, 3 * dp(22)
    end,
    draw = function(panel, p, c, x, y, w)
        local names, at = entries(panel, c)
        local row, col = dp(22), p.c
        local pos = at + (c.shift or 0)
        local n = #names
        for i = math.floor(pos) - 1, math.floor(pos) + 2 do
            local d = i - pos
            local a = 1 - math.abs(d) * 0.62
            if a > 0 then
                p:text(names[(i - 1) % n + 1], x, math.floor(y + row + d * row), w, faded(col.text, col.card, a), { size = SIZE, middle = row })
            end
        end
    end,
    down = function(_, c) c.shift = 0 end,
    move = function(panel, c, _x, _y, _dx, dy)
        c.shift = (c.shift or 0) - dy / dp(22)
        local steps = math.floor(c.shift + 0.5)
        if steps ~= 0 then c.shift = c.shift - steps * KIND.loop.go(panel, c, steps) end
    end,
    up = function(_, c) c.shift = nil end,
    tap = function(panel, c, _x, y)
        if y < dp(22) then KIND.loop.go(panel, c, -1) elseif y > 2 * dp(22) then KIND.loop.go(panel, c, 1) end
    end,
    --- Turns the loop. The user's own value is a place in it only as long as it is the value. Returns 1.
    go = function(panel, c, steps)
        local s = c.spec
        local names, at = entries(panel, c)
        local list = s.options or s.presets
        local to = (at - 1 + steps) % #names + 1
        local o = list[to] or list[steps > 0 and 1 or #list]
        if s.presets then o = o[2] end
        panel:set(c, o)
        return 1
    end,
}
KIND.presets = KIND.loop

--- A colour: a patch of it. A tap opens the picker, and what is picked there is the value at once.
KIND.color = {
    size = function() return dp(44), Style.q(1) end,
    draw = function(panel, p, c, x, y, w, h)
        local rgb = Theme.rgb(panel:value(c)) or { 0, 0, 0 }
        local top, one = y + math.floor((h - dp(26)) / 2), math.max(1, dp(1))
        p:round(x, top, w, dp(26), dp(6), p.c.pill)
        p:pure(x + one, top + one, w - 2 * one, dp(26) - 2 * one, dp(5), rgb)
    end,
    tap = function(panel, c)
        local standard = c.spec.standard -- "#rrggbb", or a function that says it
        require("apps/kos/ui/colorpicker").open{
            title = c.spec.name, value = panel:value(c), standard = type(standard) == "function" and standard() or type(standard) == "string" and standard or nil,
            changed = function(hex) panel:set(c, hex) c.was_set = nil end,
        }
    end,
}

---------------------------------------------------------------- the panel

local PAD = { { "1", "2", "3", "4", "5", "6", "⌫" }, { "7", "8", "9", "0", ".", "−", "✓" } }

local function unitGap(s) return s.unit == "°" and 0 or Style.size(4) end

local Panel
local function class()
    if Panel then return Panel end
    Panel = Style.panel():extend{ specs = nil, state = nil, changed = nil, show_parent = nil, max_height = nil }
    local base = Panel.init

    function Panel:init()
        self.items = {}
        for i, s in ipairs(self.specs) do self.items[i] = { spec = s, kind = Values.kind(s), zoom = 0 } end
        base(self)
        local Screen = Device.screen
        local range = function()
            return (self.active or self.scroll_from) and Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } or self.dimen
        end
        for name, ges in pairs{ Down = "touch", Move = "pan", HoldMove = "hold_pan", Up = "pan_release", HoldUp = "hold_release",
            Flick = "swipe", Still = "hold" } do
            self.ges_events["Control" .. name] = { GestureRange:new{ ges = ges, range = range } }
        end
        self:setWidth(self.width, self.max_height)
    end

    function Panel:value(c) return self.state[c.spec.key] end

    function Panel:measure(text, bold, size)
        local t = require("ui/widget/textwidget"):new{ text = text, face = require("ui/font"):getFace("cfont", size or SIZE), bold = bold, padding = 0 }
        local w = t:getSize().w
        t:free()
        return w
    end

    --- Room for the longest usual value, so that nothing moves under the finger.
    local function valueWidth(panel, c)
        local s = c.spec
        local digits = c.kind == "color" and "#888888" or c.kind == "dial" and "-180" or c.kind == "arrow" and s.from < 1e-3 and "8.88e-88" or (c.kind == "arrow" or c.kind == "presets") and "8.888e8" or nil
        if not digits then
            local after = math.max(0, #(tostring(s.step or 1):match("%.(%d+)") or ""))
            digits = ("%." .. after .. "f"):format(math.abs(s.min) > math.abs(s.max) and s.min or s.max)
            if s.min < 0 and digits:sub(1, 1) ~= "-" then digits = "-" .. digits end
        end
        return panel:measure(digits, true)
    end

    function Panel:setWidth(width, max_height)
        self.width, self.max_height = width, max_height or self.max_height
        -- Everything stands in the cells of the grid (ui/grid.lua): a name begins in its cell, a value in the next free one, and the
        -- control again. So values and controls of different rows stand below each other by themselves.
        local Grid, q = require("apps/kos/ui/grid"), Style.q(1)
        local side, gap = Grid.inset(), 2 * Grid.inset()
        local function cells(px) return Grid.up(px + gap) end
        local room = Grid.down(width) - 2 * side
        local boxes = {}
        for i, c in ipairs(self.items) do
            local s, kind = c.spec, KIND[c.kind]
            local text = 0
            if c.kind ~= "switch" then
                c.name_w = self:measure(s.name, nil, s.index and SIGN) + (s.index and self:measure(s.index, nil, INDEX) or 0)
                c.name_size = nil
                local function whole() -- a whole name, smaller, not a cut one
                    local name, size = s.name .. (c.name_unit or ""), SIZE
                    while c.name_w > room and size > 7 and not s.index do
                        size = size - 1
                        c.name_w, c.name_size = self:measure(name, nil, size), size
                    end
                end
                c.name_unit = nil
                whole()
                text = cells(c.name_w)
                c.value_at = text
                if kind.knob then
                    c.unit_w = s.unit and self:measure(s.unit) + unitGap(s) or 0
                    c.knob = valueWidth(self, c) + c.unit_w
                    if c.unit_w > 0 and c.kind ~= "dial" and c.knob + dp(56) > room then -- no room for the unit in the knob: it stands with the name
                        c.knob, c.unit_w, c.name_unit = c.knob - c.unit_w, 0, ", " .. s.unit
                        c.name_w = self:measure(s.name .. c.name_unit, nil, c.name_size)
                        whole()
                        text = cells(c.name_w)
                    end
                elseif c.kind ~= "loop" then
                    c.value_w = valueWidth(self, c)
                    c.unit_w = s.unit and self:measure(s.unit) + unitGap(s) or 0
                    text = text + cells(c.value_w + c.unit_w)
                end
            end
            c.w, c.h = kind.size(self, c, room - text)
            c.w = math.min(c.w, room)
            if text + c.w <= room then
                c.box = { w = text + c.w, h = Grid.up(c.h) }
                c.x, c.y, c.line = text, math.floor((c.box.h - c.h) / 2), c.box.h
            else -- too narrow: the control goes below its name
                c.line = q
                c.box = { w = math.max(math.min(text, room), c.w), h = c.line + Grid.up(c.h) }
                c.x, c.y = 0, c.line
            end
            c.box.w = Grid.up(c.box.w + 2 * side) - 2 * side
            boxes[i] = c.box
        end
        local places, h = Values.flow(boxes, room, 2 * side)
        -- Values that stand alone in their rows form a column: their controls start at the same place.
        local column, alone = 0, {}
        for i, c in ipairs(self.items) do
            local next_one = places[i + 1]
            if places[i].x == 0 and not (next_one and next_one.x > 0) and c.kind ~= "switch" and c.y < c.line then
                alone[#alone + 1], column = c, math.max(column, c.x)
            end
        end
        for _i, c in ipairs(alone) do
            c.x = math.max(c.x, math.min(column, room - c.w))
            c.box.w = c.x + c.w
        end
        for i, c in ipairs(self.items) do
            c.left, c.top = side + places[i].x, places[i].y + math.floor((places[i].h - c.box.h) / 2)
        end
        -- Too high for its place, and wide enough for two: the second half goes beside the first.
        local half, widest = Grid.down((room + 2 * side) / 2) - 2 * side, 0
        for _i, c in ipairs(self.items) do widest = math.max(widest, c.box.w) end
        if h > (self.max_height or math.huge) and widest <= half then
            local total = 0
            for _i, c in ipairs(self.items) do total = total + c.box.h end
            local x, y, highest = 0, 0, 0
            for _i, c in ipairs(self.items) do
                if x == 0 and y > 0 and y + c.box.h / 2 > total / 2 then x, y = half + 2 * side, 0 end
                c.left, c.top = side + x, y
                y = y + c.box.h
                highest = math.max(highest, y)
            end
            h = highest
        end
        self.full = h
        self.height = math.min(self.full, self.max_height or self.full)
        self.offset = math.max(0, math.min(self.offset or 0, self.full - self.height))
        self.dimen.w, self.dimen.h = width, self.height
    end

    --- True when the highest control has no room, so that it would never be seen.
    function Panel:tooLow()
        local highest = 0
        for _i, c in ipairs(self.items) do highest = math.max(highest, c.box.h) end
        return self.full > self.height and highest > self.height - dp(8)
    end

    --- Shown whole or not at all: no line is cut in half at the edge.
    function Panel:seen(c)
        local y = c.top - self.offset
        return self.full <= self.height or y >= -dp(6) and y + c.box.h <= self.height - dp(8) + dp(6)
    end

    function Panel:repaint()
        -- e-ink: at most four pictures a second while the finger moves, and always the last one
        if Device:hasEinkScreen() and self.active then
            if self.waiting then return end
            self.waiting = function() self.waiting = nil; UIManager:setDirty(self.show_parent, "ui", self.dimen) end
            return UIManager:scheduleIn(0.25, self.waiting)
        end
        UIManager:setDirty(self.show_parent, "ui", self.dimen)
    end

    --- What was pulled past its end goes back, as a spring does.
    function Panel:comeBack(c)
        local time = require("ui/time")
        local far, began = c.past or 0, time.now()
        if far == 0 then return end
        local function step()
            if self.active == c or not self.items then return end
            c.past = far * (1 - Motion.ease(time.to_s(time.now() - began), Motion.NUDGE_SPEED))
            if math.abs(c.past) < 0.5 then c.past = 0 end
            self:repaint()
            if c.past ~= 0 then UIManager:scheduleIn(0.012, step) end
        end
        step()
    end

    --- Inside a page with a margin it moves that much, so that its cells are those of the grid. What one touches moves too.
    local function shift(self) return require("apps/kos/ui/grid").near(self.dimen.x) - self.dimen.x end

    --- The value of control c was set for good: it glows once.
    function Panel:confirm(c)
        Motion.pulse(function()
            local d = self.dimen
            local x, y, w, h = c.left + c.x, c.top - self.offset + c.y, c.w, c.h
            if c.value_x then x, y, w, h = c.value_x - dp(6), c.value_y + dp(4), c.value_w + c.unit_w + dp(12), c.line - dp(8) end
            if y < 0 or y + h > self.height then return end
            return { x = d.x + shift(self) + x, y = d.y + y, w = w, h = h }
        end)
    end

    function Panel:set(c, v)
        if v == self:value(c) then return end
        c.was_set = true
        self.state[c.spec.key] = v
        if self.changed then self.changed(c.spec.key, v) end
        self:repaint()
    end

    function Panel:draw(p)
        local col = p.c
        p:rect(0, 0, self.width, self.height, col.card)
        local over = shift(self)
        if over ~= 0 then p.x = p.x + over end
        for _i, c in ipairs(self.items) do
            local y = c.top - self.offset
            if self:seen(c) then
                local s = c.spec
                if c.kind ~= "switch" then
                    p:text(s.name .. (c.name_unit or ""), c.left, y, c.name_w + 2, col.text2, { size = s.index and SIGN or c.name_size or SIZE, middle = c.line })
                    if s.index then -- low and small after the name, as in a formula
                        p:text(s.index, c.left + self:measure(s.name, nil, SIGN), y + dp(7), c.name_w + 2, col.text2, { size = INDEX, middle = c.line })
                    end
                end
                if c.kind == "presets" or c.kind == "color" then -- a name and its number: two things
                    local x = c.left + c.value_at
                    local text = c.edit or Values.fmt(self:value(c))
                    local tw = p:measure(text, { size = SIZE, bold = true })
                    p:text(text, x, y, c.value_w + c.w, col.text, { size = SIZE, bold = true, middle = c.line })
                    if c.edit then p:rect(x, y + math.floor(c.line / 2) + dp(11), math.max(tw, dp(10)), math.max(1, dp(2)), col.accent) end
                    if s.unit then p:text(s.unit, x + tw + unitGap(s), y, c.unit_w + 2, col.text, { size = SIZE, middle = c.line }) end
                    c.value_x, c.value_y = x, y
                end
                KIND[c.kind].draw(self, p, c, c.left + c.x, y + c.y, c.w, c.h)
            end
        end
        if over ~= 0 then p.x = p.x - over end
        if self.full > self.height then -- more to see: where this part lies in the whole
            local w = math.min(self.width / 3, dp(160))
            p:rect(math.floor((self.width - w) / 2 + self.offset / self.full * w), self.height - dp(4), math.floor(w * self.height / self.full), dp(2), col.pill)
        end
        if self.editing then self:drawPad(p) end
    end

    ------------------------------------------------------------ typing

    function Panel:padRect()
        local h = math.min(self.height, 2 * dp(44))
        local c = self.editing
        local low = c.value_y + c.line / 2 < self.height - h -- the number itself stays in sight
        return 0, low and self.height - h or 0, math.min(self.width, dp(420)), h
    end

    function Panel:drawPad(p)
        local x, y, w, h = self:padRect()
        local cell_w, cell_h = w / 7, h / 2
        p:rect(0, y, self.width, h, p.c.bar)
        for r, row in ipairs(PAD) do
            for k, key in ipairs(row) do
                p:text(key, math.floor(x + (k - 1) * cell_w), math.floor(y + (r - 1) * cell_h), math.floor(cell_w),
                    key == "✓" and p.c.accent or p.c.text, { size = 18, align = "center", middle = math.floor(cell_h) })
            end
        end
    end

    function Panel:edit(c)
        self:finish()
        self.editing, c.edit, self.fresh = c, Values.fmt(self:value(c)), true
        self:repaint()
    end

    --- Ends typing. What is no number changes nothing.
    function Panel:finish()
        local c = self.editing
        if not c then return end
        local v = Values.read(c.spec, c.edit)
        self.editing, c.edit = nil, nil
        if v and Values.fmt(v) ~= Values.fmt(self:value(c)) then
            self:set(c, v)
            c.was_set = nil
            self:confirm(c)
        end
        self:repaint()
    end

    function Panel:key(key)
        local c = self.editing
        if key == "✓" then return self:finish() end
        if key == "⌫" then c.edit = self.fresh and "" or c.edit:gsub("−$", "-"):sub(1, -2)
        else
            if key == "−" then key = "-" end
            c.edit = (self.fresh and key ~= "-" and "" or c.edit) .. key
            if key == "-" then c.edit = c.edit:sub(1, 1) == "-" and c.edit:sub(2, -2) or "-" .. c.edit:sub(1, -2) end -- changes the sign
        end
        self.fresh = false
        self:repaint()
    end

    ------------------------------------------------------------ the finger

    local function at(self, pos)
        local x, y = pos.x - self.dimen.x, pos.y - self.dimen.y
        if self.editing then
            local px, py, pw, ph = self:padRect()
            if y >= py and y < py + ph then
                local row = PAD[math.floor((y - py) / (ph / 2)) + 1]
                return nil, nil, x >= px and x < px + pw and row[math.floor((x - px) / (pw / 7)) + 1] or "none"
            end
        end
        x = x - shift(self)
        for _i, c in ipairs(self.items) do
            local cx, cy = x - c.left - c.x, y - (c.top - self.offset) - c.y
            if self:seen(c) then
                if cx >= -dp(4) and cx < c.w + dp(4) and cy >= 0 and cy < c.h then return c, "control" end
                if c.value_x and x >= c.value_x - dp(4) and x < c.value_x + c.value_w + c.unit_w + dp(6)
                    and y >= c.value_y and y < c.value_y + c.line then return c, "value" end
            end
        end
        -- just beside everything: the nearest control is meant
        local best, least = nil, dp(12) ^ 2
        for _i, c in ipairs(self.items) do
            local cx, cy = x - c.left - c.x, y - (c.top - self.offset) - c.y
            local far = math.max(-cx, 0, cx - c.w) ^ 2 + math.max(-cy, 0, cy - c.h) ^ 2
            if self:seen(c) and far < least then best, least = c, far end
        end
        if best then return best, "control" end
    end

    local function inner(self, c, pos)
        return pos.x - self.dimen.x - shift(self) - c.left - c.x, pos.y - self.dimen.y - (c.top - self.offset) - c.y
    end

    function Panel:rest(seconds)
        if self.resting then UIManager:unschedule(self.resting) end
        self.resting = nil
        local c = self.active
        if not c or c.kind == "loop" or c.kind == "presets" or c.zoom >= 3 then return end
        self.resting = function()
            self.resting = nil
            c.zoom = c.zoom + 1
            if KIND[c.kind].finer then KIND[c.kind].finer(self, c) end
            self:repaint()
            self:rest(REST_AGAIN)
        end
        UIManager:scheduleIn(seconds, self.resting)
    end

    function Panel:onControlDown(_a, ges)
        self:release()
        local c, part = at(self, ges.pos)
        if part ~= "control" or not KIND[c.kind].move then self.scroll_from = not c and self.offset or nil return false end
        self:finish()
        self.active, self.from, self.moved = c, ges.pos:copy(), false
        self:rest(REST)
        return false -- the tap that may follow is still wanted
    end

    function Panel:onControlMove(_a, ges)
        local c = self.active
        if not c then
            if self.scroll_from and self.full > self.height and ges.start_pos and self.dimen:contains(ges.start_pos) then
                local want, most = self.scroll_from + ges.start_pos.y - ges.pos.y, self.full - self.height
                self.offset = Motion.enabled() and math.floor(Motion.stretch(want, 0, most, self.height / 3) + 0.5)
                    or math.max(0, math.min(most, want))
                self:repaint()
                return true
            end
            return false
        end
        local x, y = inner(self, c, ges.pos)
        if not self.moved then
            self.moved = true
            local fx, fy = inner(self, c, self.from)
            if KIND[c.kind].down then KIND[c.kind].down(self, c, fx, fy) end
        end
        KIND[c.kind].move(self, c, x, y, ges.pos.x - self.from.x, ges.pos.y - self.from.y)
        self.from = ges.pos:copy()
        self:rest(REST)
        self:repaint()
        return true
    end
    Panel.onControlHoldMove = Panel.onControlMove

    --- The finger is gone. Returns true when it was on a control.
    function Panel:release()
        local c = self.active
        self.scroll_from = nil
        if not c then
            local inside = math.max(0, math.min(self.full - self.height, self.offset))
            if inside ~= self.offset then -- scrolled past an end
                Motion.settle(self.dimen, 0, inside - self.offset)
                self.offset = inside
                self:repaint()
            end
            return false
        end
        self.active = nil
        self:rest()
        c.zoom = 0
        if KIND[c.kind].up then KIND[c.kind].up(self, c) end
        if c.was_set then c.was_set = nil self:confirm(c) end
        self:repaint()
        return true
    end
    function Panel:onControlUp() return self:release() end
    function Panel:onControlHoldUp() return self:release() end
    function Panel:onControlFlick() return self:release() end
    function Panel:onControlStill() return self.active ~= nil end

    function Panel:onPanelTap(_a, ges)
        local c, part, key = at(self, ges.pos)
        if part == "control" and KIND[c.kind].knob and c.value_x then -- a tap on the number itself is for typing
            local x, y = ges.pos.x - self.dimen.x - shift(self) - c.value_x, ges.pos.y - self.dimen.y - c.value_y
            if x >= -dp(4) and x < c.value_w + c.unit_w + dp(4) and y >= 0 and y < c.line then part = "value" end
        end
        self:release()
        if key then
            if key ~= "none" then self:key(key) end
            return true
        end
        if self.editing and not (part == "value" and c == self.editing) then self:finish() end
        if part == "value" and c.kind ~= "color" then
            if c ~= self.editing then self:edit(c) end
        elseif part then
            local kind, x, y = KIND[c.kind], inner(self, c, ges.pos)
            if kind.tap then
                kind.tap(self, c, x, y)
                if c.was_set then c.was_set = nil self:confirm(c) end
            elseif c.kind ~= "ruler" then -- the arrow and the hand jump to the finger
                kind.down(self, c, x, y)
                if kind.up then kind.up(self, c) end
                if c.was_set then c.was_set = nil self:confirm(c) end
                self:repaint()
            end
        end
        return true
    end

    function Panel:onCloseWidget()
        self.active = nil
        self:rest()
        if self.waiting then UIManager:unschedule(self.waiting) self.waiting = nil end
    end

    return Panel
end

function Controls.new(o)
    o.max_height, o.height = o.height, 0
    return class():new(o)
end

return Controls
