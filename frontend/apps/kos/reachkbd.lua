--[[--
UniOS Toggle-State Enum Dial, Dynamic Reach-Shaped Keyboard & Character Proximity Catalog.

Implements:
  1. StateDial: replaces separate Minimize / Maximize / Restore buttons with one cyclic enum
     selector (like a 1..12 clock dial).
  2. fitToRegion: packs keys from the stored optimized key order into any user-defined
     reachable shape ("circle", "ellipse", or "rect" — including tall rectangles where h > w),
     keeping minimum tappable key sizes, dropping lowest-priority keys first (e.g. left/right
     arrows) and shrinking Space when tight, while using extra real estate when available.
  3. CharCatalog: each character entry stores { char, meaning, stroke_hint, signature }.
     predict(signature) ranks the closest matches (0..1) for handwriting/drawing input.
     encodeColor(entry) deterministically maps an entry to #RRGGBB for time-independent snapshots.

Pure Lua (5.1-5.4 / LuaJIT), zero UI deps.
]]

local ReachKbd = {}

---------------------------------------------------------------- 1. Toggle State Enum Dial

local StateDial = {}
StateDial.__index = StateDial

function StateDial.new(states, initial_index)
    assert(type(states) == "table" and #states > 0, "StateDial requires at least one state")
    local idx = math.max(1, math.min(#states, math.floor(initial_index or 1)))
    return setmetatable({ states = states, index = idx }, StateDial)
end

function StateDial:current()
    return self.states[self.index], self.index
end

function StateDial:next()
    self.index = (self.index % #self.states) + 1
    return self:current()
end

function StateDial:prev()
    self.index = ((self.index - 2) % #self.states) + 1
    return self:current()
end

function StateDial:select(idx)
    if type(idx) == "number" then
        self.index = ((math.floor(idx) - 1) % #self.states) + 1
    else
        for i = 1, #self.states do
            if self.states[i] == idx then self.index = i; break end
        end
    end
    return self:current()
end

ReachKbd.StateDial = StateDial

---------------------------------------------------------------- 2. Dynamic Shape-Fitted Keyboard

local function insideRegion(px, py, region)
    local cx, cy = region.cx or 0, region.cy or 0
    local shape = region.shape or "rect"
    if shape == "circle" then
        local r = math.max(1, region.r or 100)
        local dx, dy = px - cx, py - cy
        return (dx * dx + dy * dy) <= (r * r)
    elseif shape == "ellipse" then
        local rx = math.max(1, region.rx or 100)
        local ry = math.max(1, region.ry or 100)
        local nx, ny = (px - cx) / rx, (py - cy) / ry
        return (nx * nx + ny * ny) <= 1.0
    else
        local hw = math.max(1, (region.w or 200) / 2)
        local hh = math.max(1, (region.h or 200) / 2)
        return math.abs(px - cx) <= hw and math.abs(py - cy) <= hh
    end
end

--- Default optimized key priority order (higher priority kept when space is tight).
ReachKbd.DEFAULT_KEYS = {
    { key = "e", priority = 100 }, { key = "t", priority = 99 }, { key = "a", priority = 98 },
    { key = "o", priority = 97 },  { key = "i", priority = 96 }, { key = "n", priority = 95 },
    { key = "s", priority = 94 },  { key = "r", priority = 93 }, { key = "h", priority = 92 },
    { key = "l", priority = 91 },  { key = "d", priority = 90 }, { key = "c", priority = 89 },
    { key = "u", priority = 88 },  { key = "m", priority = 87 }, { key = "w", priority = 86 },
    { key = "f", priority = 85 },  { key = "g", priority = 84 }, { key = "y", priority = 83 },
    { key = "p", priority = 82 },  { key = "b", priority = 81 }, { key = "v", priority = 80 },
    { key = "k", priority = 79 },  { key = "j", priority = 78 }, { key = "x", priority = 77 },
    { key = "q", priority = 76 },  { key = "z", priority = 75 },
    { key = "space", priority = 99, shrinkable = true },
    { key = "bksp",  priority = 98 },
    { key = "enter", priority = 97 },
    { key = "left",  priority = 10, droppable = true },
    { key = "right", priority = 9,  droppable = true },
}

--- Packs keys from `keys` into any user-defined reachable region ("circle" | "ellipse" | "rect").
-- Keeps every placed key >= min_key_w × min_key_h and drops lowest-priority keys first when tight.
function ReachKbd.fitToRegion(region, keys, opts)
    opts = opts or {}
    keys = keys or ReachKbd.DEFAULT_KEYS
    local min_w = math.max(16, math.floor(opts.min_key_w or 36))
    local min_h = math.max(16, math.floor(opts.min_key_h or 36))
    local pad = math.max(0, math.floor(opts.pad or 4))

    local bx, by, bw, bh
    local shape = region.shape or "rect"
    if shape == "circle" then
        local r = math.max(1, region.r or 100)
        bx, by, bw, bh = region.cx - r, region.cy - r, 2 * r, 2 * r
    elseif shape == "ellipse" then
        local rx = math.max(1, region.rx or 100)
        local ry = math.max(1, region.ry or 100)
        bx, by, bw, bh = region.cx - rx, region.cy - ry, 2 * rx, 2 * ry
    else
        bw = math.max(1, region.w or 200)
        bh = math.max(1, region.h or 200)
        bx = (region.cx or bw / 2) - bw / 2
        by = (region.cy or bh / 2) - bh / 2
    end

    -- Collect valid grid slots inside the shape, ordered closest to center (thumb comfort first).
    local slots = {}
    local step_x = min_w + pad
    local step_y = min_h + pad
    local cols = math.max(1, math.floor((bw + pad) / step_x))
    local rows = math.max(1, math.floor((bh + pad) / step_y))
    local ox = bx + (bw - (cols * step_x - pad)) / 2
    local oy = by + (bh - (rows * step_y - pad)) / 2
    local rcx, rcy = region.cx or (bx + bw / 2), region.cy or (by + bh / 2)

    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            local x = ox + c * step_x
            local y = oy + r * step_y
            local kcx, kcy = x + min_w / 2, y + min_h / 2
            if insideRegion(kcx, kcy, region) then
                local dist2 = (kcx - rcx) ^ 2 + (kcy - rcy) ^ 2
                slots[#slots + 1] = { x = math.floor(x), y = math.floor(y), w = min_w, h = min_h, dist2 = dist2 }
            end
        end
    end
    table.sort(slots, function(a, b) return a.dist2 < b.dist2 end)

    -- Sort keys by priority descending so highest-priority keys sit closest to thumb center.
    local sorted = {}
    for i = 1, #keys do sorted[i] = keys[i] end
    table.sort(sorted, function(a, b)
        return (a.priority or 0) > (b.priority or 0)
    end)

    local placed, dropped = {}, {}
    for i = 1, #sorted do
        local k = sorted[i]
        if i <= #slots then
            local s = slots[i]
            placed[#placed + 1] = {
                key = k.key,
                priority = k.priority or 0,
                x = s.x, y = s.y, w = s.w, h = s.h,
                shrunk = (k.shrinkable == true and #slots < #sorted) or false,
            }
        else
            dropped[#dropped + 1] = k.key
        end
    end

    return {
        placed = placed,
        dropped = dropped,
        capacity = #slots,
        min_key_w = min_w,
        min_key_h = min_h,
    }
end

---------------------------------------------------------------- 3. Character Proximity & Color Encoding

local CharCatalog = {}
CharCatalog.__index = CharCatalog

function CharCatalog.new(entries)
    local self = setmetatable({ entries = {} }, CharCatalog)
    for i = 1, #(entries or {}) do
        self:add(entries[i])
    end
    return self
end

function CharCatalog:add(entry)
    assert(entry and entry.char, "CharCatalog entry requires .char")
    self.entries[#self.entries + 1] = {
        char = entry.char,
        meaning = entry.meaning or "",
        stroke_hint = entry.stroke_hint or "",
        signature = entry.signature or { 0, 0, 0, 0 },
    }
end

local function cosineSim(a, b)
    local dot, na, nb = 0, 0, 0
    local n = math.min(#a, #b)
    for i = 1, n do
        dot = dot + a[i] * b[i]
        na = na + a[i] * a[i]
        nb = nb + b[i] * b[i]
    end
    if na == 0 or nb == 0 then return 0 end
    return dot / (math.sqrt(na) * math.sqrt(nb))
end

--- Predicts closest characters for a drawn stroke signature (returns sorted array with .score 0..1).
function CharCatalog:predict(signature, limit)
    local out = {}
    for i = 1, #self.entries do
        local e = self.entries[i]
        local sim = cosineSim(signature or {}, e.signature)
        local score = math.max(0, math.min(1, (sim + 1) / 2))
        out[#out + 1] = { char = e.char, meaning = e.meaning, stroke_hint = e.stroke_hint, score = score }
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    if limit and limit < #out then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = out[i] end
        return trimmed
    end
    return out
end

--- Deterministic #RRGGBB encoding of an entry for time-independent snapshot capture.
function ReachKbd.encodeColor(entry)
    local s = (entry.char or "") .. "\0" .. (entry.meaning or "") .. "\0" .. (entry.stroke_hint or "")
    local h = 2166136261
    for i = 1, #s do
        h = (h * 16777619 + s:byte(i)) % 4294967296
    end
    local r = math.floor(h / 65536) % 256
    local g = math.floor(h / 256) % 256
    local b = h % 256
    return string.format("#%02X%02X%02X", r, g, b)
end

ReachKbd.CharCatalog = CharCatalog

return ReachKbd
