-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Overlap: which things on the screen may lie over each other (masih 2026-12-23).

    priority 1, 2, 3 ...            never overlaps anything else that has a priority of 1 or more,
                                    nor a place that may be covered at any moment (Android's bars,
                                    which come and go). 1 is served first.
    priority 0, -1 ... -math.huge   may be covered by anything. The lower, the further back.

    Overlap.solve(items, area, maybe_covered) -> placed, left_out
        items   { {id, x, y, w, h, priority, min_w, min_h}, ... }: the wanted places
        placed  the same items with their real places, from the back to the front
        left_out  ids with a priority of 1 or more for which there is no room even at min_w x min_h.
                  They are not shown rather than laid over something.
An item keeps its wanted place when it is free, otherwise it moves the shortest way; only when no
place is large enough does it shrink, both sides by the same share, no further than its minimum.

Pure (tools/corridor/overlap_test.lua). Saved as functions/overlapRule.function: change both together.
]]

local Overlap = {}

function Overlap.touch(a, b)
    return a.w > 0 and a.h > 0 and b.w > 0 and b.h > 0
        and a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

-- The free place for a w x h rectangle nearest to (x, y), or nil. The nearest one always has each
-- side at its wanted value or against an edge of something, so only those are tried.
local function nearest(x, y, w, h, area, taken)
    if w > area.w or h > area.h then return nil end
    local function values(want, lo, hi, size, axis, length)
        local list, seen = {}, {}
        local function add(v)
            if v >= lo and v <= hi - size and not seen[v] then seen[v] = true list[#list + 1] = v end
        end
        add(math.max(lo, math.min(want, hi - size)))
        add(lo) add(hi - size)
        for _, t in ipairs(taken) do add(t[axis] + t[length]) add(t[axis] - size) end
        return list
    end
    local xs = values(x, area.x, area.x + area.w, w, "x", "w")
    local ys = values(y, area.y, area.y + area.h, h, "y", "h")
    local best, best_d
    for _, cy in ipairs(ys) do
        for _, cx in ipairs(xs) do
            local d = (cx - x) ^ 2 + (cy - y) ^ 2
            if not best_d or d < best_d then
                local r, free = { x = cx, y = cy, w = w, h = h }, true
                for _, t in ipairs(taken) do if Overlap.touch(r, t) then free = false break end end
                if free then best, best_d = r, d end
            end
        end
    end
    return best
end

function Overlap.solve(items, area, maybe_covered)
    local order = {}
    for i, it in ipairs(items) do order[i] = { it = it, i = i } end
    table.sort(order, function(a, b)
        if a.it.priority ~= b.it.priority then return a.it.priority < b.it.priority end
        return a.i < b.i
    end)
    local taken, placed, left_out = {}, {}, {}
    for _, r in ipairs(maybe_covered or {}) do taken[#taken + 1] = r end
    local function put(it, r)
        placed[#placed + 1] = { id = it.id, priority = it.priority, x = r.x, y = r.y, w = r.w, h = r.h }
    end
    for _, o in ipairs(order) do -- 0 and below, from the back
        if o.it.priority <= 0 then put(o.it, o.it) end
    end
    for _, o in ipairs(order) do
        local it = o.it
        if it.priority > 0 then
            local min_w, min_h = math.min(it.min_w or it.w, it.w), math.min(it.min_h or it.h, it.h)
            local function at(share)
                return nearest(it.x, it.y, math.floor(min_w + (it.w - min_w) * share),
                    math.floor(min_h + (it.h - min_h) * share), area, taken)
            end
            local r = at(1)
            if not r then
                r = at(0)
                if r then -- the largest share that still finds a place
                    local lo, hi = 0, 1
                    for _ = 1, 10 do
                        local mid = (lo + hi) / 2
                        local try = at(mid)
                        if try then r, lo = try, mid else hi = mid end
                    end
                end
            end
            if r then taken[#taken + 1] = r put(it, r) else left_out[#left_out + 1] = it.id end
        end
    end
    return placed, left_out
end

return Overlap
