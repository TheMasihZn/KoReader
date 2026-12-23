--[[--
The numbers behind UniOS's controls: which control a value gets, and what a touch or a typed text makes of it.
Plain Lua. The web controls (IntellijCommunityAndroid, apps/web-runtime/uniosUi.js) do exactly the same; the examples
of functions/uiControls.function are run on both.

A program describes a value:
    { key = "angle", name = "Start angle", unit = "°", type = "angle" }              dial
    { key = "n", name = "Pendulums", options = { 1, 2, 3 } }                         endless loop
    { key = "g", name = "Gravity", presets = { { "Earth", 9.81 }, … } }              number and loop of names
    { key = "on", name = "Friction", type = "bool" }                                 switch
    { key = "l", name = "Rod", open = true, from = 0.1, to = 100, min =, max = }     arrow on a logarithmic line
    { key = "d", name = "Friction", min = 0, max = 2, step = 0.01, loop = true }     ruler
]]

local Values = {}

local function clamp(v, a, b) return math.min(b, math.max(a, v)) end

function Values.kind(s)
    return s.type == "bool" and "switch" or s.options and "loop" or s.presets and "presets"
        or s.type == "angle" and "dial" or s.open and "arrow" or "ruler"
end

--- A number as text: four digits that count, powers of ten outside 0.001 … 100000.
function Values.fmt(v)
    if v == 0 then return "0" end
    local a = math.abs(v)
    if a >= 1e5 or a < 1e-3 then
        local digits, sign, power = ("%.2e"):format(v):match("^(.-)e([+-])0*(%d+)$")
        return digits:gsub("%.?0+$", "") .. "e" .. (sign == "-" and "-" or "") .. power
    end
    return ("%.10g"):format(tonumber(("%.4g"):format(v)))
end

--- `v` held inside the range, or turned round where the range is a loop.
function Values.inside(s, v)
    if s.loop then return (v - s.min) % (s.max - s.min) + s.min end
    return clamp(v, s.min, s.max)
end

--- The step of a ruler next to `v`. zoom = 0 whole steps, 1 tenths of a step, …
function Values.snap(s, v, zoom)
    local q = (s.step or 1) / 10 ^ (zoom or 0)
    return tonumber(("%.10f"):format(math.floor(Values.inside(s, v) / q + 0.5) * q))
end

--- The value at the decade `u` of a logarithmic line (u = 2 is 100), with more digits the deeper the zoom.
function Values.along(s, u, zoom)
    return clamp(tonumber(("%." .. (3 + (zoom or 0)) .. "g"):format(10 ^ u)), s.min or 1e-30, s.max or math.huge)
end

--- An angle in degrees: 0 … 360 for a full circle, else −180 … 180, or up to s.max on both sides.
function Values.turn(s, v)
    local w = s.full and v % 360 or (v + 180) % 360 - 180
    return s.max and clamp(w, -s.max, s.max) or w
end

local function number(text)
    text = text:gsub("\219([\176-\185])", function(c) return string.char(c:byte() - 128) end) -- Persian digits
        :gsub("\217([\160-\169])", function(c) return string.char(c:byte() - 112) end) -- Arabic digits
        :gsub("\217\171", "."):gsub(",", "."):gsub("\226\136\146", "-"):match("^%s*(.-)%s*$")
    local v = not text:find("[^%d%.eE+-]") and tonumber(text)
    return v and v > -math.huge and v < math.huge and v or nil
end

--- A typed text as a value of `s`, or false when it is no number.
function Values.read(s, text)
    local v = number(text)
    if not v then return false end
    local kind = Values.kind(s)
    if kind == "dial" then return s.max and clamp(v, -s.max, s.max) or v end
    local any = kind == "arrow" or kind == "presets"
    return clamp(v, s.min or any and 1e-30 or -math.huge, s.max or math.huge)
end

--- Places boxes { w =, h = } in rows of width `width`, `gap` apart. Returns { { x =, y =, h = row height } … }, height.
-- Boxes keep their size: a row is never stretched to look full.
function Values.flow(boxes, width, gap)
    local out, x, y, row, first = {}, 0, 0, 0, 1
    local function close(last)
        for i = first, last do out[i].h = row end
        y, x, row, first = y + row, 0, 0, last + 1
    end
    for i, b in ipairs(boxes) do
        if x > 0 and x + b.w > width then close(i - 1) end
        out[i] = { x = x, y = y }
        x, row = x + b.w + gap, math.max(row, b.h)
    end
    close(#boxes)
    return out, y
end

return Values
