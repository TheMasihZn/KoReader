--[[--
Every icon is one point: the centre of mass of its ink, not the middle of its box (masih, 2026-12-31). Where a part puts an icon,
that point stands on the line of the grid (ui/grid.lua) and not the box, so a flag, a bell or an arrow stands as straight as a circle.

    Mass.of(key, bb, box)        its centre (Manifold.centre, ui/manifold.lua) in parts of the box, 0 to 1, remembered under `key`; box = its ink is dark on white, without transparency
    Mass.move(cx, cy, w, h)      pure: how far the box goes so that its middle is where the centre was, in whole pixels

It is computed from the shape: no icon is moved by hand, and a new icon needs nothing.  Test: tests/kos/masstest.lua
]]
local Mass = {}

function Mass.move(cx, cy, w, h)
    return math.floor((0.5 - cx) * w + 0.5), math.floor((0.5 - cy) * h + 0.5)
end

local known = {}
function Mass.of(key, bb, box)
    local hit = known[key]
    if not hit then
        local w, h = bb:getWidth(), bb:getHeight()
        local step = math.max(1, math.floor(math.min(w, h) / 48)) -- a large picture is read coarsely
        local nx, ny = math.floor(w / step), math.floor(h / step)
        local cx, cy = require("apps/kos/ui/manifold").centre(nx, ny, function(x, y)
            local c = bb:getPixel(x * step, y * step)
            if box then return 255 - c:getColor8().a end
            return c:getColorRGB32().alpha
        end)
        hit = cx and { cx / nx, cy / ny } or { 0.5, 0.5 }
        known[key] = hit
    end
    return hit[1], hit[2]
end

return Mass
