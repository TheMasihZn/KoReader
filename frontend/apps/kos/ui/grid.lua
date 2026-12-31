--[[--
The one grid of UniOS: every part stands on it, so that no two parts are out of line with each other (masih, 2026-12-31), and the
grid itself is drawn, as a very fine dashed line, straight here and round or bent where a page packs its parts that way.

A cell is one quantum wide and high (apps/kos/ui/quantum.lua). The first cell begins in the upper left corner of the screen; what is
left over lies at the right side and in the bar at the lower end. In a cell everything begins at the same distance from its left line.

    Grid.at(u, v)              pure: the crossing of line u and line v, in cells, as a point in cells: the shape of the space.
                               This is the only place that says it; flat now. Another space (a manifold, a lens) is another function here.
    Grid.near(px, q), down(px, q), up(px, q)   pure: the line nearest to px, before it, after it
    Grid.inset()               where a word or an icon begins in its cell, in pixels: an icon of 24 dp has it on both sides
    Grid.rect(r, w, h)         a window: its edges on the nearest lines, inside w x h
    Grid.shown(), Grid.lines(paint, w, h)      is it drawn; calls paint(x, y) for each pixel of its lines

Programs do nothing for it: windows, rows, button rows and lists place their parts on it by themselves.
Setting kos_grid = false: the lines are not drawn; the places stay.  Test: tools/windowTests/run.sh grid
]]

local Quantum = require("apps/kos/ui/quantum")

local Grid = {}

function Grid.at(u, v) return u, v end

function Grid.down(px, q) q = q or Quantum.rows(1) return math.floor(px / q + 1e-6) * q end
function Grid.up(px, q) q = q or Quantum.rows(1) return math.ceil(px / q - 1e-6) * q end
function Grid.near(px, q) q = q or Quantum.rows(1) return math.floor(px / q + 0.5) * q end

--- Pure: a part `h` high below what ends at `y`: where it is painted, and where it ends. A line that separates (a few pixels) takes no
-- room, an empty space only what is more than half a row.
function Grid.row(y, h, empty, q)
    q = q or Quantum.rows(1)
    if h <= q / 8 then return y, y end
    if empty then return y, y + (h > q / 2 and Grid.near(h, q) or 0) end
    local rows = math.max(1, math.ceil((h - q / 8) / q)) * q
    return y + (rows > h and math.floor((rows - h) / 2) or 0), y + rows
end

--- A window with a frame of `border` pixels: the frame lies on the lines of the grid, what is in it begins on them.
function Grid.stand(x, w, border, room)
    local q = Quantum.rows(1)
    local at = Grid.near(x + border, q)
    if at + w - border > room and at >= q then at = Grid.down(math.max(0, room - w + 2 * border), q) end
    return at - border
end

--- The width of what lies between the two insets of a window that is as many whole cells wide as `w` needs, at most `most` pixels.
function Grid.content(w, most)
    local i = 2 * Grid.inset()
    return math.max(Quantum.rows(1), math.min(Grid.up(w + i), Grid.down(most))) - i
end

function Grid.inset() return (1 + Quantum.padding()) * Quantum.px() end

function Grid.rect(r, w, h)
    local q = Quantum.rows(1)
    local out = { w = math.min(Grid.up(r.w), Grid.down(w)), h = r.h }
    out.x = math.max(0, math.min(Grid.near(r.x), Grid.down(w - out.w)))
    out.y = r.y
    if h then
        out.h = math.min(Grid.up(r.h), Grid.down(h))
        out.y = math.max(0, math.min(Grid.near(r.y), Grid.down(h - out.h)))
    end
    return out, q
end

return Grid
