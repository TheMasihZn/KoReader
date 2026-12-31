--[[--
Every icon is one point: the centre of mass of its ink, not the middle of its box (masih, 2026-12-31). Where a part puts an icon,
that point stands on the line of the grid (ui/grid.lua) and not the box, so a flag, a bell or an arrow stands as straight as a circle.

    Mass.centre(w, h, ink)       pure: ink(x, y) = how much is painted at a pixel (0 = nothing) → the centre in parts of the box, 0 to 1
    Mass.of(key, bb, box)        the same of a picture, remembered under `key`; box = its ink is dark on white, without transparency
    Mass.move(cx, cy, w, h)      pure: how far the box goes so that its middle is where the centre was, in whole pixels

It is computed from the shape: no icon is moved by hand, and a new icon needs nothing.  Test: tests/kos/masstest.lua
]]
local Mass = {}

function Mass.centre(w, h, ink)
    local sum, sx, sy = 0, 0, 0
    for y = 0, h - 1 do for x = 0, w - 1 do
        local m = ink(x, y)
        if m > 0 then sum, sx, sy = sum + m, sx + m * (x + 0.5), sy + m * (y + 0.5) end
    end end
    if sum == 0 then return 0.5, 0.5 end
    return sx / sum / w, sy / sum / h
end

function Mass.move(cx, cy, w, h)
    return math.floor((0.5 - cx) * w + 0.5), math.floor((0.5 - cy) * h + 0.5)
end

local known = {}
function Mass.of(key, bb, box)
    local hit = known[key]
    if not hit then
        local w, h = bb:getWidth(), bb:getHeight()
        local step = math.max(1, math.floor(math.min(w, h) / 48)) -- a large picture is read coarsely
        local cx, cy = Mass.centre(math.floor(w / step), math.floor(h / step), function(x, y)
            local c = bb:getPixel(x * step, y * step)
            if box then return 255 - c:getColor8().a end
            return c:getColorRGB32().alpha
        end)
        hit = { cx, cy }
        known[key] = hit
    end
    return hit[1], hit[2]
end

return Mass
