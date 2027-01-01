-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The one sign for waiting (functions/loadingPlaceholder.function).

masih, 2027-01-01: "when something is going on, we wait for an update from somewhere else, or the LLM works and the token isn't generated yet,
the font of the part that is going to be updated has to start burning, by the same Fourier formula."

Whatever the part shows now, text, LaTeX or an icon, stays as it is and can be read; the line around it burns, in the fire of the start of UniOS
(apps/kos/animator.lua). It ends in the moment the new content is there.

    local done = Loading.start(widget, o)   -- a widget on the screen, with its dimen
    …
    done()                                  -- the fire is gone; the widget shows its new content itself
        o.parent                            the window to paint in, when the widget has no show_parent
        o.painting                          the widget is painted right after this in any case
        o.part = function(widget, x, y)     only this part of it burns: returns x, y, w, h on the screen; nil: nothing now
    Loading.last(text)                      such a part: the last line of a TextBoxWidget or ScrollTextWidget, where the next word comes

    Loading.says(text)                      does it say by itself that something is going on? "Loading…"

    local fire = Loading.fire(window)       for what is no widget: fire:read(bb, x, y, w, h) each time after it was painted, fire:stop(), or
                                            fire:leave() when that is painted anew in any case
    Loading.edge(ink, w, h, r), Loading.map(k)     pure

What it costs: the fire, 64 frames, is drawn once and kept (made.lua), 24 of them are shown a second. The part is looked at when it was painted, not for each picture. A
picture only writes the pixels of the line, nothing is laid out or painted for it. On a slow device there are fewer pictures, so that it never
takes more than a quarter of the time. Nobody sees it: nothing runs. E-ink: one still picture. The web programs have the same as U.load(element, promise).
]]

local ffi = require("ffi")

local Loading = { FRAMES = 24, SUB = 4, CELL = 2.5, LINE = 3, FLOOR = 0.7, MOST = 0.25 } -- SUB: points of the map to a cell of the fire; CELL: its size in dp; LINE: how wide the line is, in dp

local floor, max, min = math.floor, math.max, math.min

---------------------------------------------------------------- the fire

local maps, count, side -- bytes of all frames one after another

local function readAll(path)
    local f = io.open(path, "rb")
    local s = f and f:read("*a")
    if f then f:close() end
    return s
end

--- The fire the user has chosen for the start (program Animator), else the one that comes with UniOS; and its text.
local function theFire()
    local Animator = require("apps/kos/animator")
    local ok, own = pcall(function() return require("datastorage"):getDataDir() .. "/settings/fire.record" end)
    local here = debug.getinfo(1, "S").source:match("^@(.*)loading%.lua$") or "frontend/apps/kos/ui/"
    for _i, path in ipairs{ ok and own or "", here .. "fire.record" } do
        local text = readAll(path)
        local fine, fire = pcall(Animator.read, text or "")
        if fine and fire and #fire > 0 then return fire, text end
    end
    return Animator.fire(32, 5), ""
end

local function drawMaps(fire)
    local player, n, sub = require("apps/kos/animator").play(fire), fire.n, Loading.SUB
    local m, i = ffi.new("uint8_t[?]", side * side * count), 0
    for k = 1, count do
        player:go(k)
        local level = player.level
        for y = 0, side - 1 do
            local v = (y + 0.5) / sub - 0.5
            local up = floor(v)
            v = v - up
            local a, b = up % n * n, (up + 1) % n * n
            for x = 0, side - 1 do
                local u = (x + 0.5) / sub - 0.5
                local left = floor(u)
                u = u - left
                local l, r = left % n + 1, (left + 1) % n + 1
                m[i] = floor(((level[a + l] * (1 - u) + level[a + r] * u) * (1 - v) + (level[b + l] * (1 - u) + level[b + r] * u) * v) * 85 + 0.5)
                i = i + 1
            end
        end
    end
    return ffi.string(m, i)
end

--- Frame k (any whole number) as a square of bytes, heat 0 to 255, and its side. It has no edges: left goes on at the right, top at the bottom.
function Loading.map(k)
    if not maps then
        local fire, text = theFire()
        count, side = #fire, fire.n * Loading.SUB
        local ok, kept = pcall(function() -- drawn once, then only read ("Clear space" takes it away)
            local Made = rawget(_G, "G_reader_settings") and require("apps/kos/made") -- no store outside UniOS
            return (Made.get("fire", Made.name(text) .. " " .. Loading.SUB, function()
                Made.drop("fire") -- of a fire chosen before
                return drawMaps(fire)
            end))
        end)
        maps = ok and #kept == side * side * count and kept or drawMaps(fire)
    end
    return ffi.cast("const uint8_t *", maps) + k % count * side * side, side
end

---------------------------------------------------------------- the line around what is there

--- ink: w × h bytes, 0 = ground, 255 = letter. Returns as many bytes for the line around it, r pixels wide: 255 beside a letter,
-- less the further away, 0 where the letter itself or nothing is.
function Loading.edge(ink, w, h, r)
    local out, round, reach = ffi.new("uint8_t[?]", w * h), {}, math.ceil(r)
    for y = -reach, reach do
        for x = -reach, reach do
            local a = max(0, 1 - math.sqrt(x * x + y * y) / (r + 1))
            if a > 0 and (x ~= 0 or y ~= 0) then round[#round + 1] = { x, y, a } end
        end
    end
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local i = y * w + x
            local c = ink[i]
            -- in the middle of a stroke nothing has to be spread: its neighbours do it
            if c > 0 and not (c == 255 and x > 0 and y > 0 and x < w - 1 and y < h - 1
                    and ink[i - 1] == 255 and ink[i + 1] == 255 and ink[i - w] == 255 and ink[i + w] == 255) then
                for j = 1, #round do
                    local o = round[j]
                    local px, py = x + o[1], y + o[2]
                    if px >= 0 and py >= 0 and px < w and py < h then
                        local v = c * o[3]
                        if v > out[py * w + px] then out[py * w + px] = v end
                    end
                end
            end
        end
    end
    for i = 0, w * h - 1 do out[i] = floor(out[i] * (255 - ink[i]) / 255 + 0.5) end
    return out
end

local function bytesOf(bb)
    local BB = require("ffi/blitbuffer")
    local t = bb:getType()
    return t == BB.TYPE_BBRGB32 and 4 or t == BB.TYPE_BB8 and 1 or nil
end

-- What is most often there is the ground, all that differs from it the letters.
local function look(bb, x, y, w, h)
    local bytes = bytesOf(bb)
    if not bytes then return end
    local x2, y2 = min(x + w, bb:getWidth()), min(y + h, bb:getHeight())
    x, y = max(0, x), max(0, y)
    if x2 <= x or y2 <= y then return end
    if bb:getRotation() ~= 0 then x, y, w, h = bb:getPhysicalRect(x, y, x2 - x, y2 - y) else w, h = x2 - x, y2 - y end
    local stride, colours = tonumber(bb.stride), min(bytes, 3)
    local data = ffi.cast("uint8_t *", bb.data)
    local raw = {}
    for row = 0, h - 1 do raw[row + 1] = ffi.string(data + (y + row) * stride + x * bytes, w * bytes) end
    return { x = x, y = y, w = w, h = h, bytes = bytes, raw = table.concat(raw), colours = colours }
end

local function lineOf(p, r)
    local w, h, bytes, colours = p.w, p.h, p.bytes, p.colours
    local raw = ffi.cast("const uint8_t *", p.raw)
    local ground, strongest = {}, 0
    for c = 0, colours - 1 do
        local count, best = ffi.new("int32_t[256]"), 0
        for i = c, w * h * bytes - 1, bytes do count[raw[i]] = count[raw[i]] + 1 end
        for v = 1, 255 do if count[v] > count[best] then best = v end end
        ground[c] = best
    end
    local ink = ffi.new("uint8_t[?]", w * h)
    for i = 0, w * h - 1 do
        local d = 0
        for c = 0, colours - 1 do d = max(d, math.abs(raw[i * bytes + c] - ground[c])) end
        ink[i] = d
        strongest = max(strongest, d)
    end
    p.n = 0
    if strongest < 24 then return p end -- nothing is written there
    for i = 0, w * h - 1 do ink[i] = floor(ink[i] * 255 / strongest + 0.5) end
    local edge = Loading.edge(ink, w, h, r)
    local n = 0
    for i = 0, w * h - 1 do if edge[i] > 7 then n = n + 1 end end
    local px, py, strong = ffi.new("int32_t[?]", n), ffi.new("int32_t[?]", n), ffi.new("float[?]", n)
    n = 0
    for i = 0, w * h - 1 do
        if edge[i] > 7 then
            px[n], py[n], strong[n] = i % w, floor(i / w), edge[i] / 255
            n = n + 1
        end
    end
    p.px, p.py, p.strong, p.n = px, py, strong, n
    return p
end

local reach = {} -- how far the line goes out at each heat: most of the fire is warm, little of it hot, and both have to be seen
for v = 0, 255 do reach[v] = math.sqrt(v / 255) end

-- Writes the line in frame k; k nil: as it was without the fire. Next to the letter it always glows a little; the hotter it is, the further it reaches.
local function draw(p, bb, k)
    if p.n == 0 or bytesOf(bb) ~= p.bytes then return end
    local Style = require("apps/kos/winstyle")
    local hot, dark = Style.palette(Style.dark()).opposite, require("device").screen.night_mode and bb:getInverse() == 0 -- the finished picture is turned round at night
    local r, g, b = hot[1], hot[2], hot[3]
    if p.bytes == 1 then r = floor(0.299 * r + 0.587 * g + 0.114 * b) end
    if dark then r, g, b = 255 - r, 255 - g, 255 - b end
    local map, side = Loading.map(k or 0)
    local step = Loading.SUB / max(1, Style.dp(Loading.CELL))
    local bytes, stride, raw = p.bytes, tonumber(bb.stride), ffi.cast("const uint8_t *", p.raw)
    local data = ffi.cast("uint8_t *", bb.data)
    local base, wide, least = p.y * stride + p.x * bytes, p.w * bytes, Loading.FLOOR
    for i = 0, p.n - 1 do
        local x, y = p.px[i], p.py[i]
        local to, from = data + base + y * stride + x * bytes, raw + y * wide + x * bytes
        local a = 0
        if k then
            local near = p.strong[i]
            a = max(0, min(1, (near + reach[map[floor((p.y + y) * step) % side * side + floor((p.x + x) * step) % side]] - 0.75) * 1.8), least * (2 * near - 1))
        end
        to[0] = from[0] + (r - from[0]) * a
        if bytes == 4 then
            to[1] = from[1] + (g - from[1]) * a
            to[2] = from[2] + (b - from[2]) * a
        end
    end
end

---------------------------------------------------------------- picture after picture

local Fire = {}
Fire.__index = Fire

-- When a window paints itself whole, a part that isn't painted with it is no longer there (another page, a new layout): its fire rests until it is.
-- Called between two paintings: within one, others (apps/kos/ui/motion.lua) have a paintTo of their own there and put the old one back.
local function belongs(f, window)
    if f.at == window then return end
    f.at = window
    if not rawget(window, "_fires") then
        local fires, paint = setmetatable({}, { __mode = "k" }), window.paintTo
        window._fires = fires
        function window.paintTo(self, ...)
            for fire in pairs(fires) do fire.fresh = false end
            paint(self, ...)
            for fire in pairs(fires) do if not fire.fresh then fire.p = nil end end
        end
    end
    window._fires[f] = true
end

-- A closed window ends its fires, also one that has not made its first picture yet.
local function endsWith(f, window)
    if not rawget(window, "_burns") then
        local burns, closed = setmetatable({}, { __mode = "k" }), window.onCloseWidget
        window._burns = burns
        function window.onCloseWidget(self, ...)
            for fire in pairs(burns) do fire:leave() end
            if closed then return closed(self, ...) end
        end
    end
    window._burns[f] = true
end

local function now() return require("ui/time").to_s(require("ui/time").now()) end
local function frame() return floor(now() * Loading.FRAMES) end -- all that burns shows the same one

--- window: the window the part is in, or a function that returns it; nil: it stands still.
function Loading.fire(window)
    local f = setmetatable({ window = window }, Fire)
    f.tick = function() f:next() end
    return f
end

function Fire:where()
    if type(self.window) == "function" then return self.window() end
    return self.window
end

--- The part was just painted into bb: it is looked at again, when it isn't what it was, and burns on.
function Fire:read(bb, x, y, w, h)
    if self.over then return end
    local p = look(bb, floor(x), floor(y), math.ceil(w), math.ceil(h))
    local old = self.p
    if p then
        if old and old.raw == p.raw and old.w == p.w then old.x, old.y = p.x, p.y p = old
        else p = lineOf(p, max(1, require("apps/kos/winstyle").dp(Loading.LINE))) end
    end
    self.p, self.fresh = p, true
    if not p then return end
    local window = self:where()
    local Screen = require("device").screen
    self.direct = bb:getWidth() == Screen:getWidth() and bb:getHeight() == Screen:getHeight()
    draw(p, bb, frame())
    if window and not self.over then endsWith(self, window) end
    if p.n > 0 and window and not self.waiting and not require("device"):hasEinkScreen() then
        self.waiting = true
        require("ui/uimanager"):scheduleIn(1 / Loading.FRAMES, self.tick)
    end
end

-- Only its own pixels, in its own window. False: it can't be done.
function Fire:paint(window, k)
    local p = self.p
    if not self.direct or require("device").screen.bb:getRotation() ~= 0 then return false end
    return require("apps/kos/ui/own").paint(window, require("ui/geometry"):new{ x = p.x, y = p.y, w = p.w, h = p.h }, function(bb) if self.p == p then draw(p, bb, k) end end) -- it may be painted a little later
end

function Fire:next()
    self.waiting = false
    local window = self:where()
    if self.over or not window or not self.p or self.p.n == 0 then return end
    if window ~= self.itself then belongs(self, window) end
    local UIManager, Seen = require("ui/uimanager"), require("apps/kos/ui/seen")
    self.waiting = true
    if not Seen.now(window) then return Seen.wait(window, self.tick) end
    local start = now()
    if not self:paint(window, frame()) then UIManager:setDirty(window, "ui", self.region and self.region()) end
    UIManager:scheduleIn(0, function() -- after the painting
        if self.over then return end
        local work = now() - start
        self.work = (self.work or work) * 0.8 + work * 0.2
        UIManager:scheduleIn(max(1 / Loading.FRAMES - work, self.work / Loading.MOST - work), self.tick)
    end)
end

--- No more fire; who calls it has painted what is there now.
function Fire:leave()
    self.over = true
    require("ui/uimanager"):unschedule(self.tick)
    require("apps/kos/ui/seen").forget(self.tick)
end

--- No more fire; the line is taken away, nothing else is painted.
function Fire:stop()
    if self.over then return end
    self:leave()
    local window = self:where()
    if not window or not self.p or self.p.n == 0 then return end
    if not self:paint(window) then require("ui/uimanager"):setDirty(window, "ui", self.region and self.region()) end
end

--- `widget` burns until the function that this returns is called.
function Loading.start(widget, o)
    if widget._loading then return widget._loading end
    o = o or {}
    local fire = Loading.fire(o.parent or widget.show_parent or widget)
    fire.region, fire.itself = function() return widget.dimen end, widget
    local own, paint = rawget(widget, "paintTo"), widget.paintTo
    function widget.paintTo(self, bb, x, y, ...)
        paint(self, bb, x, y, ...)
        if o.part then
            local px, py, w, h = o.part(self, x, y)
            if px then fire:read(bb, px, py, w, h) end
        else
            local d = self.dimen and self.dimen.w > 0 and self.dimen or self:getSize()
            fire:read(bb, x, y, d.w, d.h)
        end
    end
    if not o.painting then require("ui/uimanager"):setDirty(fire.window, "ui", widget.dimen) end
    widget._loading = function()
        if not widget._loading then return end
        widget.paintTo, widget._loading = own, nil
        fire:stop()
    end
    return widget._loading
end

--- Does this text say that something is going on? "Loading…", "Thinking… (tap to stop)"
function Loading.says(text)
    text = text:gsub("%s*%b()%s*$", "")
    return (text:match("…%s*$") or text:match("%.%.%.%s*$")) ~= nil
end

function Loading.last(widget, x, y)
    local t = widget.text_widget or widget
    local all = t.vertical_string_list and #t.vertical_string_list or 0
    local line = all - (t.virtual_line_num or 1) + 1
    if line < 1 or line > t:getVisLineCount() then return end -- the end isn't on the screen
    local high = t:getLineHeight()
    return x, y + (line - 1) * high, t.width, high
end

return Loading
