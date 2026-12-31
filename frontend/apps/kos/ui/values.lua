-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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
    { key = "ink", name = "Ink", type = "color" }                                    colour, "#rrggbb": a tap opens the picker
]]

local Values = {}

local function clamp(v, a, b) return math.min(b, math.max(a, v)) end

function Values.kind(s)
    return s.type == "bool" and "switch" or s.type == "color" and "color" or s.options and "loop" or s.presets and "presets"
        or s.type == "angle" and "dial" or s.open and "arrow" or "ruler"
end

--- A number as text: four digits that count, powers of ten outside 0.001 … 100000.
function Values.fmt(v)
    if type(v) == "string" then return v end -- a colour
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

--- A typed text as a value of `s`, or false when it is none.
function Values.read(s, text)
    if s.type == "color" then
        local hex = text:lower():match("^%s*#?(%x+)%s*$") or ""
        if #hex == 3 then hex = hex:gsub("%x", "%0%0") end
        return #hex == 6 and "#" .. hex or false
    end
    local v = number(text)
    if not v then return false end
    local kind = Values.kind(s)
    if kind == "dial" then return s.max and clamp(v, -s.max, s.max) or v end
    local any = kind == "arrow" or kind == "presets"
    return clamp(v, s.min or any and 1e-30 or -math.huge, s.max or math.huge)
end

--- "#rrggbb" as hue (0 … 360), saturation and brightness (0 … 1).
function Values.toHsv(hex)
    local r, g, b = tonumber(hex:sub(2, 3), 16) / 255, tonumber(hex:sub(4, 5), 16) / 255, tonumber(hex:sub(6, 7), 16) / 255
    local top = math.max(r, g, b)
    local d = top - math.min(r, g, b)
    local h = d == 0 and 0 or top == r and (g - b) / d % 6 or top == g and (b - r) / d + 2 or (r - g) / d + 4
    return h * 60, top == 0 and 0 or d / top, top
end

--- Red, green and blue, 0 … 255, of a hue, saturation and brightness.
function Values.fromHsv(h, s, v)
    local out = {}
    for i, n in ipairs{ 5, 3, 1 } do
        local k = (n + h / 60) % 6
        out[i] = math.floor((v - v * s * math.max(0, math.min(k, 4 - k, 1))) * 255 + 0.5)
    end
    return out
end

function Values.toHex(h, s, v) return ("#%02x%02x%02x"):format(unpack(Values.fromHsv(h, s, v))) end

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
