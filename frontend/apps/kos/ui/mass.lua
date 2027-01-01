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

-- ink(x, y) of a picture, read as it lies in memory where that is possible: every pixel of every icon is read while UniOS starts.
local function reader(bb, box)
    if bb.data and bb.getType and bb:getType() == require("ffi/blitbuffer").TYPE_BBRGB32 and bb:getRotation() == 0 and bb:getInverse() == 0 then
        local data, wide = require("ffi").cast("ColorRGB32 *", bb.data), tonumber(bb.stride) / 4
        return function(x, y)
            local c = data[y * wide + x]
            local least = math.min(c.r, c.g, c.b)
            return box and 255 - least or c.alpha * (255 - least) / 255
        end
    end
    return function(x, y) return Mass.ink(bb:getPixel(x, y), box) end
end

local known = {}
function Mass.of(key, bb, box)
    local hit = known[key]
    if not hit then
        local w, h = bb:getWidth(), bb:getHeight()
        local step = math.max(1, math.floor(math.min(w, h) / 200)) -- a large picture is read coarsely
        local nx, ny = math.floor(w / step), math.floor(h / step)
        local ink = reader(bb, box)
        local cx, cy = require("apps/kos/ui/manifold").centre(nx, ny, function(x, y) return ink(x * step, y * step) end)
        hit = cx and { cx / nx, cy / ny } or { 0.5, 0.5 }
        known[key] = hit
    end
    return hit[1], hit[2]
end

--- The darkest places of the whole (1) and of its four quarters (2 to 5), and the emptiest ones of these (6 to 9): { x, y, ink }, 0 to 1.
local function signs(picture, box)
    local best, pw, ph, ink = {}, picture:getWidth(), picture:getHeight(), reader(picture, box)
    for k = 1, 9 do best[k] = { 0, 0, k < 6 and -1 or 1e9 } end
    for j = 0, 15 do for i = 0, 15 do
        local m = ink(math.floor((i + 0.5) * pw / 16), math.floor((j + 0.5) * ph / 16))
        local quarter = math.floor(i / 8) + 2 * math.floor(j / 8)
        local x, y = (i + 0.5) / 16, (j + 0.5) / 16
        local a, b, c = best[1], best[2 + quarter], best[6 + quarter]
        if m > a[3] then a[1], a[2], a[3] = x, y, m end
        if m > b[3] then b[1], b[2], b[3] = x, y, m end
        if m < c[3] then c[1], c[2], c[3] = x, y, m end
    end end
    return best
end

--- Centre and signs at once, and the same put back from where they were kept (apps/kos/iconstore.lua).
function Mass.all(key, bb, box)
    local cx, cy = Mass.of(key, bb, box)
    local hit = known[key]
    hit.signs = hit.signs or signs(bb, box)
    return cx, cy, hit.signs
end
function Mass.know(key, cx, cy, its) if not known[key] then known[key] = { cx, cy, signs = its } end end

--- The picture was painted with its box at x, y: its point is told to the grid (ui/grid.lua), which draws the lines through them.
function Mass.stands(bb, key, picture, box, x, y, w, h)
    local cx, cy, its = Mass.all(key, picture, box)
    local at = {}
    for i, s in ipairs(its) do at[i] = { x + s[1] * w, y + s[2] * h } end
    require("apps/kos/ui/grid").point(bb, x + cx * w, y + cy * h, at)
end

return Mass
