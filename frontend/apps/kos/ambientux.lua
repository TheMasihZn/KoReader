--[[--
UniOS Ambient UX: Cached Opposite-Color Gradient Bubbles, Loading Placeholder Alpha,
One-Layer Dwell Touch, Relumino Outline Profile, Instant Corner ALM Lookup,
Reader Highlight Guard & Bidirectional Settings Sync.

Pure Lua (5.1-5.4 / LuaJIT), zero UI deps.
]]

local AmbientUX = {}

---------------------------------------------------------------- 1. Cached Opposite-Color Bubbles

local function clamp255(v)
    return math.max(0, math.min(255, math.floor(v + 0.5)))
end

local GradientCache = {}
GradientCache.__index = GradientCache

function GradientCache.new()
    return setmetatable({ cache = {} }, GradientCache)
end

--- Computes and caches the opposite-color gradient palette for a base RGB color ONCE.
function GradientCache:getPalette(r, g, b)
    r, g, b = clamp255(r), clamp255(g), clamp255(b)
    local key = string.format("%d,%d,%d", r, g, b)
    if self.cache[key] then return self.cache[key], true end
    local opp = { r = 255 - r, g = 255 - g, b = 255 - b }
    local pal = {
        base = { r = r, g = g, b = b },
        opposite = opp,
        stops = {
            { t = 0.0, r = r, g = g, b = b },
            { t = 0.5, r = clamp255((r + opp.r) * 0.5), g = clamp255((g + opp.g) * 0.5), b = clamp255((b + opp.b) * 0.5) },
            { t = 1.0, r = opp.r, g = opp.g, b = opp.b },
        },
    }
    self.cache[key] = pal
    return pal, false
end

--- Deterministic loading-bubble positions using the cached palette (never recomputes the gradient).
function GradientCache:bubblesAt(r, g, b, count, width, height, phase)
    local pal = self:getPalette(r, g, b)
    count = math.max(1, math.floor(count or 6))
    width = math.max(1, width or 600)
    height = math.max(1, height or 800)
    phase = tonumber(phase) or 0
    local out = {}
    for i = 1, count do
        local seed = (i * 0.61803398875) % 1.0
        local x = ((seed + 0.07 * math.sin(phase + i)) % 1.0) * width
        local y = ((1.0 - ((phase * 0.18 + seed) % 1.0))) * height
        local rad = 18 + (i % 4) * 14
        out[i] = { x = x, y = y, r = rad, color = pal.opposite }
    end
    return out
end

--- Text alpha when selected / awaiting replacement (lower alpha lets bubble background show through).
function AmbientUX.placeholderAlpha(is_loading, is_selected)
    if is_loading and is_selected then return 0.30 end
    if is_loading then return 0.45 end
    if is_selected then return 0.65 end
    return 1.0
end

AmbientUX.GradientCache = GradientCache

---------------------------------------------------------------- 2. One-Layer Dwell Touch (d(pos)/dt -> 0)

local DwellDetector = {}
DwellDetector.__index = DwellDetector

function DwellDetector.new(opts)
    opts = opts or {}
    local is_eink = opts.is_eink == true
    return setmetatable({
        is_eink = is_eink,
        -- Dial down checks on e-ink / Kindle to save refreshes.
        v_threshold = opts.v_threshold or (is_eink and 20 or 35),
        hold_ms = opts.hold_ms or (is_eink and 700 or 420),
        last = nil,
        still_since = nil,
    }, DwellDetector)
end

--- Feeds a touch sample (x, y, t_ms). Returns { dwelling = bool, triggered = bool, velocity = number }.
function DwellDetector:sample(x, y, t_ms)
    if not self.last then
        self.last = { x = x, y = y, t = t_ms }
        self.still_since = nil
        return { dwelling = false, triggered = false, velocity = 0 }
    end
    local dt = math.max(1, t_ms - self.last.t)
    local dist = math.sqrt((x - self.last.x) ^ 2 + (y - self.last.y) ^ 2)
    local v = (dist / dt) * 1000 -- px/s
    self.last = { x = x, y = y, t = t_ms }

    if v <= self.v_threshold then
        if not self.still_since then self.still_since = t_ms end
        local elapsed = t_ms - self.still_since
        return { dwelling = true, triggered = elapsed >= self.hold_ms, velocity = v }
    end
    self.still_since = nil
    return { dwelling = false, triggered = false, velocity = v }
end

function DwellDetector:reset()
    self.last = nil
    self.still_since = nil
end

AmbientUX.DwellDetector = DwellDetector

---------------------------------------------------------------- 3. Relumino Outline-Native Profile

--- Minimal hard borders so Relumino Outline accessibility mode looks virtually identical to normal UI.
-- Input vs EditText are indistinguishable except weight ("bold" vs "regular").
function AmbientUX.reluminoStyle(kind, high_contrast)
    local is_edit = (kind == "edittext")
    return {
        border_width = high_contrast and 1 or 0,
        font_weight = is_edit and "regular" or "bold",
        bg_hex = high_contrast and "#0A0A0C" or "#141418",
        fg_hex = "#F4F4F6",
        outline_safe = true,
    }
end

--- Returns true on manual rescale triggers (desktop long-press or opening a menu).
function AmbientUX.shouldRescale(event_name)
    return event_name == "desktop_long_press" or event_name == "menu_open"
end

---------------------------------------------------------------- 4. Instant Corner ALM Lookup (No Dialog)

--- Picks a random/seeded row from an ALM dictionary table for long-pressing any of the 4 corners.
function AmbientUX.randomAlmEntry(dict, corner, seed)
    if type(dict) ~= "table" or #dict == 0 then return nil end
    local idx = seed and ((math.abs(math.floor(seed)) % #dict) + 1) or math.random(#dict)
    local row = dict[idx]
    if type(row) == "string" then
        return { corner = corner, index = idx, text = row, show_dialog = false }
    end
    local label = row.meaning or row.value or row.text or ""
    local key = row.key or row.word or ""
    return {
        corner = corner,
        index = idx,
        text = (key ~= "" and (key .. ": " .. label) or label),
        show_dialog = false,
    }
end

---------------------------------------------------------------- 5. Reader Highlight & Thumb-Confirm Guard

--- Tags an AI reader highlight ("red" or "blue") and marks irreversible actions for thumb confirmation.
function AmbientUX.readerAction(target, color, irreversible)
    return {
        target = target,
        highlight = (color == "blue") and "blue" or "red",
        requires_thumb_confirm = irreversible == true,
        user_responsibility = true,
    }
end

---------------------------------------------------------------- 6. Bidirectional Settings Sync

--- Merges UniOS and Android host settings by timestamp so changes reflect both ways.
-- local_map / host_map: { [key] = { value = ..., updated_at = number } }
function AmbientUX.reconcileSettings(local_map, host_map)
    local merged, push_to_host, pull_to_local = {}, {}, {}
    local keys = {}
    for k in pairs(local_map or {}) do keys[k] = true end
    for k in pairs(host_map or {}) do keys[k] = true end
    for k in pairs(keys) do
        local l = local_map and local_map[k]
        local h = host_map and host_map[k]
        if l and (not h or (l.updated_at or 0) > (h.updated_at or 0)) then
            merged[k] = l
            push_to_host[k] = l.value
        elseif h and (not l or (h.updated_at or 0) > (l.updated_at or 0)) then
            merged[k] = h
            pull_to_local[k] = h.value
        elseif l then
            merged[k] = l
        end
    end
    return { merged = merged, push_to_host = push_to_host, pull_to_local = pull_to_local }
end

return AmbientUX
