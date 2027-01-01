-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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

--- How much is seen of a pixel: white is the ground, also where an icon paints it itself.
function Mass.ink(c, box)
    c = c:getColorRGB32()
    local least = math.min(c.r, c.g, c.b)
    if box then return 255 - least end
    return c.alpha * (255 - math.min(255, least)) / 255
end

local known = {}
function Mass.of(key, bb, box)
    local hit = known[key]
    if not hit then
        local w, h = bb:getWidth(), bb:getHeight()
        local step = math.max(1, math.floor(math.min(w, h) / 200)) -- a large picture is read coarsely
        local nx, ny = math.floor(w / step), math.floor(h / step)
        local data, wide -- as it lies in memory: every pixel of every icon is read while UniOS starts
        if bb.data and bb.getType and bb:getType() == require("ffi/blitbuffer").TYPE_BBRGB32 and bb:getRotation() == 0 and bb:getInverse() == 0 then
            data, wide = require("ffi").cast("ColorRGB32 *", bb.data), tonumber(bb.stride) / 4
        end
        local cx, cy = require("apps/kos/ui/manifold").centre(nx, ny, function(x, y)
            if not data then return Mass.ink(bb:getPixel(x * step, y * step), box) end
            local c = data[y * step * wide + x * step]
            local least = math.min(c.r, c.g, c.b)
            return box and 255 - least or c.alpha * (255 - least) / 255
        end)
        hit = cx and { cx / nx, cy / ny } or { 0.5, 0.5 }
        known[key] = hit
    end
    return hit[1], hit[2]
end

--- The picture was painted with its box at x, y: its point is told to the grid (ui/grid.lua), which draws the lines through them.
function Mass.stands(bb, key, picture, box, x, y, w, h)
    local cx, cy = Mass.of(key, picture, box)
    local hit = known[key]
    if not hit.signs then -- the darkest places of its four quarters and of the whole, and the emptiest ones
        local best, empty = {}, {}
        local pw, ph = picture:getWidth(), picture:getHeight()
        for j = 0, 15 do for i = 0, 15 do
            local c = picture:getPixel(math.floor((i + 0.5) * pw / 16), math.floor((j + 0.5) * ph / 16))
            local m = Mass.ink(c, box)
            for _i, k in ipairs{ 1, 2 + math.floor(i / 8) + 2 * math.floor(j / 8) } do
                if not best[k] or m > best[k][3] then best[k] = { (i + 0.5) / 16, (j + 0.5) / 16, m } end
            end
            local k = 6 + math.floor(i / 8) + 2 * math.floor(j / 8)
            if not empty[k] or m < empty[k][3] then empty[k] = { (i + 0.5) / 16, (j + 0.5) / 16, m } end
        end end
        for k = 6, 9 do best[k] = empty[k] end
        hit.signs = best
    end
    local signs = {}
    for i, s in ipairs(hit.signs) do signs[i] = { x + s[1] * w, y + s[2] * h } end
    require("apps/kos/ui/grid").point(bb, x + cx * w, y + cy * h, signs)
end

return Mass
