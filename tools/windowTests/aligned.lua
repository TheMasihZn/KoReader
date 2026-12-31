-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Which things of a page stand on the grid of quanta (apps/kos/ui/grid.lua), measured on what is really painted.
-- local A = dofile(DIR .. "/aligned.lua"); A.record(windows) before a full repaint; A.off() → list of { what, why, x, y, w, h }, number of things
local Screen = require("device").screen
local Quantum, Grid = require("apps/kos/ui/quantum"), require("apps/kos/ui/grid")
local Style, SubScreen = require("apps/kos/winstyle"), require("apps/kos/subscreen")
local A = {}
local seen, on = {}, false

local function put(kind, text, x, y, w, h, align)
    local r = SubScreen.where()
    if r then x, y = x + r.x, y + r.y end
    if on and w > 0 and h > 0 and x < Screen:getWidth() and y < Screen:getHeight() and x + w > 0 and y + h > 0 then
        seen[#seen + 1] = { kind = kind, text = tostring(text or ""), x = x, y = y, w = w, h = h, align = align, win = on }
    end
end
local function hook(class, kind, size)
    local paint = class.paintTo
    class.paintTo = function(self, bb, x, y)
        if on then local w, h, text, align = size(self) if w then put(kind, text, x, y, w, h, align) end end
        return paint(self, bb, x, y)
    end
end
hook(require("ui/widget/textwidget"), "text", function(t)
    local s = t:getSize()
    if (t.text or ""):find("%S") then return s.w, s.h, t.text end
end)
hook(require("ui/widget/textboxwidget"), "box", function(t)
    if type(t.text) == "string" and not t.text:find("%S") then return end
    return t.width, t:getSize().h, t.text, t.alignment
end)
hook(require("ui/widget/imagewidget"), "icon", function(t) if t.hide then return end local s = t:getSize() return s.w, s.h, t.file end)
local paintIcon = Style.paintIcon
Style.paintIcon = function(bb, file, x, y, size, ...) put("icon", file, x, y, size, size) return paintIcon(bb, file, x, y, size, ...) end

--- Only what these windows paint counts.
function A.record(windows)
    seen = {}
    for _i, w in ipairs(windows) do
        if not rawget(w, "_a_paint") then
            w._a_paint = w.paintTo
            w.paintTo = function(self, ...)
                local before = on
                on = self
                local ok, err = pcall(self._a_paint, self, ...)
                on = before
                if not ok then error(err, 0) end
            end
        end
    end
end

function A.off()
    local q, inset = Quantum.rows(1), Grid.inset()
    local TOL = math.max(2, q / 20)
    local function mod(v, m) v = v % m return math.min(v, m - v) end
    local out, n, good, last = {}, 0, {}, {}
    for _i, s in ipairs(seen) do last[table.concat({ s.kind, s.text, s.x, s.y }, "|")] = s end
    local list = {}
    for _k, s in pairs(last) do list[#list + 1] = s end
    table.sort(list, function(a, b) if a.x ~= b.x then return a.x < b.x end return a.y < b.y end)
    for _i, s in ipairs(list) do
        n = n + 1
        local left, right, mid = mod(s.x - inset, q), mod(s.x + s.w + inset, q), mod(s.x + s.w / 2, q / 2)
        local fine = left <= TOL or right <= TOL or mid <= TOL
        if s.kind == "box" and s.align ~= "center" and s.align ~= "right" then fine = left <= TOL end
        if not fine and s.kind ~= "icon" then -- the word of an icon that stands right
            for _j, g in ipairs(good) do
                if g.kind == "icon" and s.x > g.x and s.x - g.x - g.w < q * 0.75 and math.abs(s.y + math.min(s.h, q) / 2 - g.y - g.h / 2) < q * 0.75 then fine = true end
            end
        end
        if not fine and s.kind == "text" then -- a number directly before its sign, which ends where the cell does
            for _j, g in ipairs(list) do
                if g ~= s and g.x > s.x and math.abs(g.x - s.x - s.w) < q * 0.4 and math.abs(g.y + g.h / 2 - s.y - s.h / 2) < q * 0.3 and mod(g.x + g.w + inset, q) <= TOL then fine = true end
            end
        end
        if not fine and s.kind == "text" then -- a unit directly behind its value
            for _j, g in ipairs(good) do
                if g.kind == "text" and math.abs(s.x - g.x - g.w) < q * 0.25 and math.abs(s.y - g.y) < q * 0.5 then fine = true end
            end
        end
        if fine then good[#good + 1] = s else
            s.why = ("%+d"):format(math.floor(((s.x - inset + q / 2) % q) - q / 2 + 0.5))
            out[#out + 1] = s
        end
    end
    local rows = {} -- from top to bottom: icons whose middle is on no line and in no middle of a row or of half a row
    for _i, s in ipairs(list) do
        if s.kind == "icon" and mod(s.y + s.h / 2, q / 4) > TOL then rows[#rows + 1] = s end
    end
    return out, n, rows
end
--- Pairs of things that lie over one another (masih, 2026-12-31, 13:34: everything has its own place). The air above and below the letters
-- of a text belongs to nobody.
function A.over()
    local last, list, out = {}, {}, {}
    for _i, s in ipairs(seen) do last[table.concat({ s.kind, s.text, s.x, s.y }, "|")] = s end
    for _k, s in pairs(last) do
        local air = s.kind == "icon" and s.w * 0.1 or 0
        local up = s.kind == "icon" and air or math.min(s.h, Quantum.rows(1)) * 0.25
        list[#list + 1] = { s = s, x0 = s.x + air, x1 = s.x + s.w - air, y0 = s.y + up, y1 = s.y + s.h - up }
    end
    for i = 1, #list do for k = i + 1, #list do
        local a, b = list[i], list[k]
        -- a dialog over a page is a window of its own
        if a.s.win == b.s.win and math.min(a.x1, b.x1) - math.max(a.x0, b.x0) > 1 and math.min(a.y1, b.y1) - math.max(a.y0, b.y0) > 1 then out[#out + 1] = { a.s, b.s } end
    end end
    return out, #list
end
return A
