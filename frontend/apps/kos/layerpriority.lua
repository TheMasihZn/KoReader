--[[--
UniOS Layer Priority, Bottom-Bar Push, Floating Keyboard Soft-Wrap, Safe Zones & Dialog Memory.

Implements the layout invariants requested for UniOS:
  1. Bar/overlay priority rule:
       - Priority > 0  (1, 2, 3, 4, ...): NEVER overlap; lower priority pushes higher ones aside.
       - Priority <= 0 (0, -1, ..., -inf): MAY overlap each other and the background.
  2. Shared bottom bar (voice + pretty Back + compact per-word buffer) pushes the keyboard
     UP instead of covering keyboard keys.
  3. WordBuffer: keeps the composing word separately from the outgoing text stream so
     keyboard translation/prediction always has a word to inspect without stealing a full bar.
  4. Floating keyboard soft-wrap ("black hole / gravitational lens"): wraps/displaces text lines
     and UI boxes around a floating keyboard rect like an image in a .doc document.
  5. Button minimum-bounds invariant: background >= icon + gap + text + padding.
  6. Camera cutout / corner safe zones (e.g. Fold inner-screen UDC dense-pixel area).
  7. DialogMemory: remembers last closed (x, y, w, h) per app to reduce dirty pixels & jumps.

Pure Lua (5.1-5.4 / LuaJIT), zero UI deps.
]]

local LayerPriority = {}

---------------------------------------------------------------- 1. Overlap & Stack

--- True iff two layers with priorities p1 and p2 are permitted to overlap.
-- Positive priorities never overlap; non-positive priorities (0, -1, ..., -inf) may overlap.
function LayerPriority.canOverlap(p1, p2)
    p1 = tonumber(p1) or 0
    p2 = tonumber(p2) or 0
    return (p1 <= 0) or (p2 <= 0)
end

--- Stacks bars anchored to "top" or "bottom" so positive-priority bars never overlap.
-- Each bar entry: { id, edge = "top"|"bottom", height, priority }.
-- Returns: { rects = { [id] = { x, y, w, h, priority, overlaps } }, top_inset, bottom_inset,
--            keyboard_bottom_y }.
function LayerPriority.stackBars(win_w, win_h, bars)
    win_w = math.max(1, math.floor(win_w or 600))
    win_h = math.max(1, math.floor(win_h or 800))

    local top_pos, bot_pos, free = {}, {}, {}
    for i = 1, #(bars or {}) do
        local b = bars[i]
        local p = tonumber(b.priority) or 0
        if p > 0 then
            if b.edge == "top" then
                top_pos[#top_pos + 1] = b
            else
                bot_pos[#bot_pos + 1] = b
            end
        else
            free[#free + 1] = b
        end
    end

    -- Higher numeric priority sits closer to the outer edge; lower priority stacks inward.
    local by_prio_desc = function(a, b)
        return (tonumber(a.priority) or 0) > (tonumber(b.priority) or 0)
    end
    table.sort(top_pos, by_prio_desc)
    table.sort(bot_pos, by_prio_desc)

    local rects = {}
    local top_y = 0
    for i = 1, #top_pos do
        local b = top_pos[i]
        local h = math.max(0, math.floor(b.height or 0))
        rects[b.id] = { x = 0, y = top_y, w = win_w, h = h, priority = b.priority, overlaps = false }
        top_y = top_y + h
    end

    local bot_y = win_h
    for i = 1, #bot_pos do
        local b = bot_pos[i]
        local h = math.max(0, math.floor(b.height or 0))
        bot_y = bot_y - h
        rects[b.id] = { x = 0, y = bot_y, w = win_w, h = h, priority = b.priority, overlaps = false }
    end

    -- Non-positive priority layers may overlap freely with edges/background.
    for i = 1, #free do
        local b = free[i]
        local h = math.max(0, math.floor(b.height or 0))
        local y = (b.edge == "top") and 0 or (win_h - h)
        rects[b.id] = { x = 0, y = y, w = win_w, h = h, priority = b.priority, overlaps = true }
    end

    return {
        rects = rects,
        top_inset = top_y,
        bottom_inset = win_h - bot_y,
        -- Keyboard sits directly above the bottom bar stack so nothing covers its keys.
        keyboard_bottom_y = bot_y,
    }
end

---------------------------------------------------------------- 2. Per-Word Buffer

local WordBuffer = {}
WordBuffer.__index = WordBuffer

--- Creates a per-word composing buffer that lives alongside the outgoing character stream.
function WordBuffer.new()
    return setmetatable({ word = "", stream = "", candidates = {} }, WordBuffer)
end

function WordBuffer:push(ch)
    if type(ch) ~= "string" or ch == "" then return self.word end
    self.stream = self.stream .. ch
    if ch:match("^%s$") then
        self.word = ""
        self.candidates = {}
    else
        self.word = self.word .. ch
    end
    return self.word
end

function WordBuffer:backspace()
    if #self.stream > 0 then
        -- UTF-8 safe single codepoint strip
        local i = #self.stream
        while i > 1 and self.stream:byte(i) >= 0x80 and self.stream:byte(i) < 0xC0 do
            i = i - 1
        end
        self.stream = self.stream:sub(1, i - 1)
    end
    if #self.word > 0 then
        local i = #self.word
        while i > 1 and self.word:byte(i) >= 0x80 and self.word:byte(i) < 0xC0 do
            i = i - 1
        end
        self.word = self.word:sub(1, i - 1)
    end
    return self.word
end

function WordBuffer:setCandidates(list)
    self.candidates = {}
    for i = 1, #(list or {}) do
        self.candidates[i] = list[i]
    end
end

function WordBuffer:replaceWord(replacement)
    if type(replacement) ~= "string" then return self.stream end
    if #self.word > 0 and self.stream:sub(-#self.word) == self.word then
        self.stream = self.stream:sub(1, #self.stream - #self.word) .. replacement
    else
        self.stream = self.stream .. replacement
    end
    self.word = replacement
    return self.stream
end

function WordBuffer:clear()
    self.word = ""
    self.stream = ""
    self.candidates = {}
end

LayerPriority.WordBuffer = WordBuffer

---------------------------------------------------------------- 3. Floating Keyboard Soft-Wrap

local function rectsOverlap(a, b)
    return a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y
end

--- Soft-wraps text lines around a floating obstacle rect (like an image in a .doc file).
-- obstacle: { x, y, w, h, margin? }
-- line_h: height of each line; start_y: starting y coordinate.
-- Returns array of { y, x, max_w, wrapped }.
function LayerPriority.softWrapLines(win_w, line_count, line_h, start_y, obstacle)
    win_w = math.max(1, math.floor(win_w or 600))
    line_count = math.max(0, math.floor(line_count or 0))
    line_h = math.max(1, math.floor(line_h or 24))
    start_y = math.floor(start_y or 0)
    local margin = obstacle and math.max(0, math.floor(obstacle.margin or 8)) or 0
    local ox1 = obstacle and (obstacle.x - margin) or 0
    local ox2 = obstacle and (obstacle.x + obstacle.w + margin) or 0
    local oy1 = obstacle and (obstacle.y - margin) or 0
    local oy2 = obstacle and (obstacle.y + obstacle.h + margin) or 0

    local lines = {}
    for i = 0, line_count - 1 do
        local y = start_y + i * line_h
        local hits = obstacle and (y < oy2 and (y + line_h) > oy1)
        if not hits then
            lines[#lines + 1] = { x = 0, y = y, max_w = win_w, wrapped = false }
        else
            local left_w = math.max(0, ox1)
            local right_w = math.max(0, win_w - ox2)
            if left_w >= right_w and left_w > 0 then
                lines[#lines + 1] = { x = 0, y = y, max_w = left_w, wrapped = true }
            elseif right_w > 0 then
                lines[#lines + 1] = { x = math.min(win_w, math.max(0, ox2)), y = y, max_w = right_w, wrapped = true }
            else
                -- Obstacle spans the full width: push line below obstacle.
                lines[#lines + 1] = { x = 0, y = oy2, max_w = win_w, wrapped = true }
            end
        end
    end
    return lines
end

--- Displaces UI view rects around a floating keyboard ("gravitational lens") so they never overlap.
function LayerPriority.deformRects(views, obstacle, win_w, win_h)
    if not obstacle then return views end
    local margin = math.max(0, math.floor(obstacle.margin or 6))
    local obs = {
        x = obstacle.x - margin,
        y = obstacle.y - margin,
        w = obstacle.w + 2 * margin,
        h = obstacle.h + 2 * margin,
    }
    local out = {}
    for i = 1, #(views or {}) do
        local v = views[i]
        local c = { id = v.id, x = v.x, y = v.y, w = v.w, h = v.h, deformed = false }
        if rectsOverlap(c, obs) then
            local above_space = obs.y
            local below_space = (win_h or 1000) - (obs.y + obs.h)
            if above_space >= c.h then
                c.y = math.max(0, obs.y - c.h)
            elseif below_space >= c.h then
                c.y = obs.y + obs.h
            elseif obs.x >= c.w then
                c.x = math.max(0, obs.x - c.w)
            else
                c.x = math.min(math.max(0, (win_w or 600) - c.w), obs.x + obs.w)
            end
            c.deformed = true
        end
        out[#out + 1] = c
    end
    return out
end

---------------------------------------------------------------- 4. Button Min-Bounds

--- Guarantees a button background is never smaller than its icon + gap + text + padding.
function LayerPriority.ensureButtonBounds(icon_w, icon_h, text_w, text_h, gap, pad_x, pad_y, bg_w, bg_h)
    icon_w, icon_h = math.max(0, icon_w or 0), math.max(0, icon_h or 0)
    text_w, text_h = math.max(0, text_w or 0), math.max(0, text_h or 0)
    gap = (icon_w > 0 and text_w > 0) and math.max(0, gap or 4) or 0
    pad_x = math.max(0, pad_x or 8)
    pad_y = math.max(0, pad_y or 6)
    local req_w = icon_w + gap + text_w + 2 * pad_x
    local req_h = math.max(icon_h, text_h) + 2 * pad_y
    return {
        w = math.max(bg_w or 0, req_w),
        h = math.max(bg_h or 0, req_h),
        min_w = req_w,
        min_h = req_h,
    }
end

---------------------------------------------------------------- 5. Cutout / Safe Zones

--- Computes safe margins and reusable top-margin widget slots around a camera cutout (e.g. Fold UDC).
-- cutout: { x, y, w, h } or nil.
function LayerPriority.safeZones(win_w, win_h, cutout)
    win_w = math.max(1, math.floor(win_w or 600))
    win_h = math.max(1, math.floor(win_h or 800))
    if not cutout or (cutout.w or 0) <= 0 or (cutout.h or 0) <= 0 then
        return { top = 0, bottom = 0, left = 0, right = 0, top_slots = {} }
    end
    local pad = 4
    local top = math.max(0, (cutout.y or 0) + cutout.h + pad)
    local slots = {}
    if cutout.x > pad * 2 then
        slots[#slots + 1] = { x = pad, y = 0, w = cutout.x - pad * 2, h = top }
    end
    local rx = cutout.x + cutout.w + pad
    if win_w - rx > pad * 2 then
        slots[#slots + 1] = { x = rx, y = 0, w = win_w - rx - pad, h = top }
    end
    return { top = top, bottom = 0, left = 0, right = 0, top_slots = slots }
end

---------------------------------------------------------------- 6. Dialog Placement Memory

local DialogMemory = {}
DialogMemory.__index = DialogMemory

function DialogMemory.new()
    return setmetatable({ places = {} }, DialogMemory)
end

function DialogMemory:remember(app_id, x, y, w, h)
    if not app_id then return end
    self.places[app_id] = { x = math.floor(x), y = math.floor(y), w = math.floor(w), h = math.floor(h) }
end

function DialogMemory:recall(app_id, win_w, win_h, default_w, default_h)
    win_w = math.max(1, math.floor(win_w or 600))
    win_h = math.max(1, math.floor(win_h or 800))
    local p = app_id and self.places[app_id]
    if not p then
        local w = math.min(win_w, math.floor(default_w or math.floor(win_w * 0.7)))
        local h = math.min(win_h, math.floor(default_h or math.floor(win_h * 0.4)))
        return { x = math.floor((win_w - w) / 2), y = math.floor((win_h - h) / 2), w = w, h = h, remembered = false }
    end
    local w = math.min(win_w, math.max(40, p.w))
    local h = math.min(win_h, math.max(40, p.h))
    local x = math.max(0, math.min(win_w - w, p.x))
    local y = math.max(0, math.min(win_h - h, p.y))
    return { x = x, y = y, w = w, h = h, remembered = true }
end

LayerPriority.DialogMemory = DialogMemory

return LayerPriority
