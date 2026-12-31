-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The rules of UniOS's lock screen, the same as the phone's (IntellijCommunityAndroid, lockscreen/…/core; in words and with
examples: functions/lockFace.function there). Nothing here needs a screen; apps/kos/lockface.lua paints it.

A face is Q/lockScreen/face.json, or face-<width>x<height>.json for exactly one size of screen:

    { background, always, light, minutes, least, layers = { { kind, x, y, w, h (parts of the screen), text, file, url, shot, color, weight, align } } }
]]

local Face = {}

Face.KINDS = { text = true, box = true, picture = true, drawing = true, widget = true, page = true }

local function round(v) return math.floor(v + 0.5) end

--- The face in a decoded file, with what is missing filled in. A layer that can't be understood is left out. Nil: no face.
function Face.check(t)
    if type(t) ~= "table" or (t.layers ~= nil and type(t.layers) ~= "table") then return nil end
    local f = { background = t.background or "#000000", minutes = math.max(1, math.floor(tonumber(t.minutes) or 10)), layers = {} }
    for _i, l in ipairs(t.layers or {}) do
        if type(l) == "table" and Face.KINDS[l.kind] then
            local x, y, w, h = tonumber(l.x), tonumber(l.y), tonumber(l.w), tonumber(l.h)
            if x and y and w and h and w > 0 and h > 0 then
                f.layers[#f.layers + 1] = { kind = l.kind, x = x, y = y, w = w, h = h, text = l.text or "", file = l.file or "", url = l.url or "", shot = l.shot or "",
                    color = l.color or "#FFFFFF", weight = l.weight or "normal", align = l.align or "center" }
            end
        end
    end
    return f
end

--- What is shown before the user made a face.
function Face.first()
    return Face.check{ layers = {
        { kind = "text", x = .1, y = .16, w = .8, h = .16, text = "{time}", weight = "thin" },
        { kind = "text", x = .1, y = .33, w = .8, h = .035, text = "{date}", color = "#C8CDD8" },
        { kind = "text", x = .1, y = .385, w = .8, h = .025, text = "{battery}%   {alarm}", color = "#C8CDD8" },
    } }
end

--- Files to look for, the first that exists counts.
function Face.names(w, h) return { ("face-%dx%d.json"):format(w, h), "face.json" } end

--- Edges are rounded, not sizes: two things that touch in the face touch on the screen.
function Face.place(l, w, h)
    local left, top = round(l.x * w), round(l.y * h)
    return left, top, math.max(1, round((l.x + l.w) * w) - left), math.max(1, round((l.y + l.h) * h) - top)
end

-- ---- words

Face.NAMES = {
    days = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" },
    months = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" },
    shortDays = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" },
    shortMonths = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" },
}

-- longest first
local PARTS = { "HH", "H", "hh", "h", "mm", "ss", "a", "EEEE", "EEE", "dd", "d", "MMMM", "MMM", "MM", "M", "yyyy", "yy" }

--- [t] is os.date("*t").
function Face.moment(pattern, t, names)
    local n = names or Face.NAMES
    local twelve, day = (t.hour + 11) % 12 + 1, (t.wday + 5) % 7 + 1
    local say = { HH = ("%02d"):format(t.hour), H = t.hour, hh = ("%02d"):format(twelve), h = twelve, mm = ("%02d"):format(t.min), ss = ("%02d"):format(t.sec),
        a = t.hour < 12 and "AM" or "PM", EEEE = n.days[day], EEE = n.shortDays[day], dd = ("%02d"):format(t.day), d = t.day,
        MMMM = n.months[t.month], MMM = n.shortMonths[t.month], MM = ("%02d"):format(t.month), M = t.month, yyyy = t.year, yy = ("%02d"):format(t.year % 100) }
    local out, i = {}, 1
    while i <= #pattern do
        local quoted = pattern:match("^'([^']*)'", i)
        if quoted then
            out[#out + 1] = quoted
            i = i + #quoted + 2
        else
            local found
            for _i, p in ipairs(PARTS) do if pattern:sub(i, i + #p - 1) == p then found = p break end end
            out[#out + 1] = found and say[found] or pattern:sub(i, i)
            i = i + (found and #found or 1)
        end
    end
    return table.concat(out)
end

--- Fills {name} and {name:argument}. other(name, argument) answers what is not the clock's; what nobody knows stays as it is.
function Face.fill(text, t, other, names)
    return (text:gsub("{([a-z]+)(:?)([^{}]*)}", function(name, colon, arg)
        if colon == "" and arg ~= "" then return nil end
        if name == "time" then return Face.moment(arg ~= "" and arg or "HH:mm", t, names) end
        if name == "date" then return Face.moment(arg ~= "" and arg or "EEEE d MMMM", t, names) end
        local s = other(name, arg)
        return s and tostring(s) or nil
    end))
end

local function lines(s) return select(2, s:gsub("\n", "")) + 1 end

--- Rows to make room for: as many as there are, or as {notifications:n} may bring, so that the letters keep their size.
function Face.rows(template, filled)
    local most = lines(template)
    for n in template:gmatch("{notifications:?([^{}]*)}") do most = most + math.max(1, tonumber(n) or 5) - 1 end
    return math.max(most, lines(filled))
end

Face.LINE = 1.2 -- a line is this much higher than its letters

--- The box decides how large the letters are. wide: the longest line at letters 100 high. One row shrinks until it fits.
function Face.size(w, h, rows, wide)
    local high = h / Face.LINE / rows
    if rows > 1 or wide <= 0 then return high end
    return math.min(high, w * 100 / wide)
end

-- ---- paper

--- "#RRGGBB" or "#AARRGGBB" as red, green, blue, alpha. White when it is no colour.
function Face.color(s)
    local a, rgb = "FF", tostring(s):match("^#(%x%x%x%x%x%x)$")
    if not rgb then a, rgb = tostring(s):match("^#(%x%x)(%x%x%x%x%x%x)$") end
    if not rgb then return 255, 255, 255, 255 end
    return tonumber(rgb:sub(1, 2), 16), tonumber(rgb:sub(3, 4), 16), tonumber(rgb:sub(5, 6), 16), tonumber(a, 16)
end

function Face.dark(s) local r, g, b = Face.color(s) return 0.299 * r + 0.587 * g + 0.114 * b < 128 end

--- Light and dark change places, the hue stays: a face made for a black, shining screen as ink on white paper.
function Face.ink(r, g, b)
    local by = 255 - math.max(r, g, b) - math.min(r, g, b)
    return r + by, g + by, b + by
end

--- Seconds until paper is drawn anew: on the round minute, so that a clock that changes every 10 minutes says 12:10, not 12:07.
function Face.wait(t, minutes)
    local step = minutes * 60
    local left = step - (t.hour * 3600 + t.min * 60 + t.sec) % step
    return left < 30 and left + step or left -- the alarm needs a moment to be set
end

return Face
