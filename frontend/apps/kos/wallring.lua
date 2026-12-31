--[[--
One step further out than the overview of the endless table (masih, 2026-12-31 21:43): the table is the surface of a black hole; who looks from it
outward sees the central timeline all around, as its accretion disk. What the timeline is made of, how its strands run and what is tied into it:
apps/kos/centraltimeline.lua. Here: where the disk lies, how it is drawn and touched.

    Ring.there()                     is there a timeline to show?
    Ring.place(W, H, corners, wide)  pure: { x, y, r, R }: r = rim of the surface, R = wide * r = edge of the disk; as large as it can be beside the
                                     balls of controls { x, y, r }
    Ring.surface(o, L)               pure: the square page L x L on the surface and back, as WallMap.bend does it: { forward, toSource }
    Ring.paint(p, o, W, H)           the disk, and beside it the message that was touched
    Ring.tap(o, x, y), Ring.hold(o, x, y, changed)   on a knot: its message; on a loose strand: tie it in, or (hold) prune it

The square lies on the round surface as in apps/kos/deviceuse.lua: X = x sqrt(1 - y^2 / 2), Y = y sqrt(1 - x^2 / 2). All of the table is on it, with the
area pi r^2 wherever one stands. The disk stands still; it is made again only when a strand is tied or pruned.
]]

local Style = require("apps/kos/winstyle")
local _ = require("gettext")
local min, max, sqrt, floor = math.min, math.max, math.sqrt, math.floor

local Ring = {}

local kept -- { T, dir, chats, state, line, shape }

local function make()
    kept.line = kept.T.join(kept.chats, kept.state)
    kept.shape = kept.T.shape(kept.line)
end

local function load()
    if kept then return kept end
    local ok, T = pcall(require, "apps/kos/centraltimeline")
    if not ok then return end
    local dir = require("apps/kos/qfractal").here() .. "/snapshots"
    local chats, state = T.load(dir)
    kept = { T = T, dir = dir, chats = chats or {}, state = state or {} }
    make()
    return kept
end

function Ring.there() return load() ~= nil end
function Ring.forget() kept = nil end -- the files are read again
function Ring.wide() return load() and kept.shape.outer or 1.6 end

function Ring.place(W, H, corners, wide)
    local gap = Style.q(1) / 4
    local function free(x, y, R)
        for _i, o in ipairs(corners or {}) do if (x - o.x) ^ 2 + (y - o.y) ^ 2 < (R + o.r + gap) ^ 2 then return false end end
        return true
    end
    local R = min(W, H) / 2 - gap
    while R > 16 do -- the nearest place to the middle, upwards or (one ball) away from it
        local one = corners and #corners == 1 and corners[1]
        local away = one and (one.x > W / 2 and -1 or 1) or 0
        for k = 0, 1, 0.05 do
            local up, side = k * max(0, H / 2 - gap - R), k * away * max(0, W / 2 - gap - R)
            if free(W / 2 + side, H / 2 - up, R) then return { x = floor(W / 2 + side), y = floor(H / 2 - up), r = floor(R / wide), R = R } end
        end
        R = R - 4
    end
    return { x = floor(W / 2), y = floor(H / 2), r = floor(R / wide), R = R }
end

function Ring.surface(o, L)
    local r, half = o.r, L / 2
    local B = {}
    function B.forward(u, v)
        u, v = max(-1, min(1, u / half - 1)), max(-1, min(1, v / half - 1))
        return o.x + r * u * sqrt(1 - v * v / 2), o.y + r * v * sqrt(1 - u * u / 2)
    end
    function B.toSource(x, y)
        x, y = (x - o.x) / r, (y - o.y) / r
        local far = sqrt(x * x + y * y)
        if far > 1 then x, y = x / far, y / far end
        local a, b, c = x * x - y * y, 2 * sqrt(2) * x, 2 * sqrt(2) * y
        local u = (sqrt(max(0, 2 + a + b)) - sqrt(max(0, 2 + a - b))) / 2
        local v = (sqrt(max(0, 2 - a + c)) - sqrt(max(0, 2 - a - c))) / 2
        return half * (1 + max(-1, min(1, u))), half * (1 + max(-1, min(1, v)))
    end
    return B
end

local function spots(o, list)
    local out = {}
    for i = 1, #list, 2 do out[#out + 1] = { o.x + list[i] * o.r, o.y + list[i + 1] * o.r } end
    return out
end

function Ring.paint(p, o, W, H)
    if not load() then return end
    local c, line, one = p.c, require("apps/kos/deviceuse").line, max(1, Style.dp(1))
    local rim = {}
    for i = 0, 120 do rim[#rim + 1] = { o.x + o.r * math.cos(i * math.pi / 60), o.y + o.r * math.sin(i * math.pi / 60) } end
    line(p, rim, one, c.pill)
    local shape, n = kept.shape, max(2, Style.dp(3))
    for _i, s in ipairs(shape.strands) do line(p, spots(o, s.points), one, s.loose and c.pill or c.text2) end
    line(p, spots(o, shape.trunk), 2 * one, c.accent)
    for _i, s in ipairs(shape.strands) do
        for _j, k in ipairs(s.knots or {}) do
            local on = Ring.said and Ring.said == k.message
            local size = on and 2 * n or n
            p:round(floor(o.x + k.x * o.r - size / 2), floor(o.y + k.y * o.r - size / 2), size, size, floor(size / 2), on and c.accent or s.loose and c.pill or c.text)
        end
    end
    local m = Ring.said
    if not m then return end
    -- in the larger room beside the disk, over nothing
    local gap = Style.q(1) / 2
    local x, y, w, h = gap, gap, W - 2 * gap, o.y - o.R - 2 * gap
    if o.x - o.R > o.y - o.R then w, h = o.x - o.R - 2 * gap, H - 2 * gap end
    local look = { size = 13 }
    local high = p:lineHeight(look)
    if w < 4 * high or h < 2 * high then return end
    local Text = require("ui/widget/textboxwidget")
    p:text((m.who or "") .. (m.time and "  " .. os.date("%Y-%m-%d %H:%M", floor(m.time)) or ""), x, y, w, c.text2, look)
    local t = Text:new{ text = m.text or "", face = require("ui/font"):getFace("cfont", 13), width = floor(w), height = floor(h - 1.5 * high), height_adjust = true, height_overflow_show_ellipsis = true,
        fgcolor = Style.color(c.text), bgcolor = Style.color(c.card) }
    t:paintTo(p.bb, p.x + floor(x), p.y + floor(y + 1.3 * high))
    t:free()
end

local function near(o, x, y)
    if not load() then return end
    local hit = kept.T.hit(kept.shape, (x - o.x) / o.r, (y - o.y) / o.r)
    return hit and (hit.distance or 0) * o.r < Style.q(1) / 2 and hit or nil
end

local function set(s, how)
    kept.state[s.chat.id or s.chat] = how
    make()
    kept.T.save(kept.dir, kept.state)
end

function Ring.tap(o, x, y)
    local hit = near(o, x, y)
    local s = hit and hit.strand
    if s and s.loose and not hit.knot then set(s, "tied")
    else Ring.said = hit and hit.knot and hit.knot.message ~= Ring.said and hit.knot.message or nil end
end

function Ring.hold(o, x, y, changed)
    local hit = near(o, x, y)
    local s = hit and hit.strand
    if not s then return end
    local items = {}
    local function add(text, how) items[#items + 1] = { text = text, callback = function() set(s, how) changed() end } end
    if s.loose then add(_("Tie into the timeline"), "tied") add(_("Prune"), "pruned") else add(_("Take out of the timeline"), "loose") end
    require("apps/kos/contextmenu").show{ title = s.chat.title or s.chat.name or _("Strand"), items = items }
end

return Ring
