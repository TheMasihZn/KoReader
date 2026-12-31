-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
FlowAround: text and items make room for a keyboard, like text around a picture in a document
(masih 2026-12-23). For screens that UniOS lays out itself; what it doesn't lay out is bent instead
(apps/kos/lens.lua). Never both for one window: a window that flows says flows_around = true.

    FlowAround.pieces(x0, x1, y0, y1, shapes, min_w)   the free pieces of a strip, left to right
    FlowAround.text(area, line_h, shapes, words, opts) places words (their widths) line by line
    FlowAround.grid(area, cell_w, cell_h, shapes, n)   places n cells of one size, column by column

shapes: rectangles {x, y, w, h} that nothing may touch. Everything here is pure
(tools/corridor/flowaround_test.lua). Saved as functions/flowAround.function: change both together.
]]

local FlowAround = {}

--- Free pieces {x0, x1} of the strip x0..x1, y0..y1, at least min_w wide.
function FlowAround.pieces(x0, x1, y0, y1, shapes, min_w)
    local free = { { x0, x1 } }
    for _, s in ipairs(shapes or {}) do
        if s.w > 0 and s.h > 0 and s.y < y1 and s.y + s.h > y0 then
            local left = {}
            for _, p in ipairs(free) do
                if s.x > p[1] then left[#left + 1] = { p[1], math.min(p[2], s.x) } end
                if s.x + s.w < p[2] then left[#left + 1] = { math.max(p[1], s.x + s.w), p[2] } end
            end
            free = left
        end
    end
    local wide = {}
    for _, p in ipairs(free) do
        if p[2] - p[1] >= (min_w or 1) then wide[#wide + 1] = p end
    end
    return wide
end

--- Breaks words into lines around the shapes. words: widths, or "\n" for a new line.
-- opts.space width of a space; opts.min_w narrowest useful piece; opts.rtl: pieces and words run from
-- right to left (Persian). A line is filled piece by piece, as a reader follows it.
-- Returns { {i, x, y}, ... } for the words that fit, and the number of the first word that did not (or nil).
-- A word wider than every piece of a free line stands alone in the widest one.
function FlowAround.text(area, line_h, shapes, words, opts)
    opts = opts or {}
    local space, placed = opts.space or 0, {}
    local i, y, waited = 1, area.y, false
    while i <= #words and y + line_h <= area.y + area.h do
        local pieces = FlowAround.pieces(area.x, area.x + area.w, y, y + line_h, shapes, opts.min_w)
        local first, last, step = 1, #pieces, 1
        if opts.rtl then first, last, step = #pieces, 1, -1 end
        local before, ended = i, false
        for p = first, last, step do
            local x0, x1 = pieces[p][1], pieces[p][2]
            local used = 0
            while i <= #words do
                local w = words[i]
                if w == "\n" then i, ended = i + 1, true break end
                local need = used > 0 and used + space + w or w
                if need > x1 - x0 then break end
                placed[#placed + 1] = { i, opts.rtl and x1 - need or x0 + need - w, y }
                used, i = need, i + 1
            end
            if ended or i > #words then break end
        end
        if i == before and #pieces > 0 then
            -- too wide here. Lines at full width come later, unless this is one already.
            local widest = pieces[1]
            for _, p in ipairs(pieces) do if p[2] - p[1] > widest[2] - widest[1] then widest = p end end
            if widest[2] - widest[1] >= area.w or waited and y + 2 * line_h > area.y + area.h then
                placed[#placed + 1] = { i, widest[1], y }
                i = i + 1
            else
                waited = true
            end
        end
        y = y + line_h
    end
    return placed, i <= #words and i or nil
end

--- Places n cells column by column from the top left, skipping every cell a shape touches.
-- Returns { {x, y}, ... }; shorter than n when the area is full.
function FlowAround.grid(area, cell_w, cell_h, shapes, n)
    local places = {}
    local cols, rows = math.max(1, math.floor(area.w / cell_w)), math.max(1, math.floor(area.h / cell_h))
    for col = 0, cols - 1 do
        for row = 0, rows - 1 do
            if #places >= n then return places end
            local x, y = area.x + col * cell_w, area.y + row * cell_h
            local free = true
            for _, s in ipairs(shapes or {}) do
                if s.x < x + cell_w and s.x + s.w > x and s.y < y + cell_h and s.y + s.h > y then free = false break end
            end
            if free then places[#places + 1] = { x, y } end
        end
    end
    return places
end

return FlowAround
