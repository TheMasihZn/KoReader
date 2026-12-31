-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The quantum: one length, and everything in UniOS takes a whole number of it (masih, 2026-12-29).

    One quantum is the height of a row of a menu WITH its padding. A part of n quanta takes n rows of the page: a row of a list
    1, Search 2, a program with its name 2. It is a pitch, so rows are stacked without anything between them.

The user has two controls, side by side (program Size, plugins/size.koplugin):

    zoom      how many pixels wide and high one quantum is. Letters and pictures follow, so a smaller one shows more rows
    padding   how much of it lies around a part, the same in the whole system

Inside a quantum everything is measured in steps: Quantum.CONTENT of them for what is in the row, and the padding above and
below. A step is a whole number of pixels, at least one, so every edge lies exactly on a pixel and n quanta are exactly n
times one. The pixels are those of the surface UniOS draws on; if that is scaled on its way to the screen, it is not counted here.

    Quantum.STEP, CONTENT      a step in dp at 100 %, steps of a row without its padding
    Quantum.PADDINGS           what the padding can be, in steps; the first is the default
    Quantum.LINE, GAP          up to LINE dp a length is the thickness of a line and stays; up to GAP it is a distance between
                               two parts, and follows the padding; above it is a size
    Quantum.KEY                a key of a keyboard is at most so many quanta wide and high
    Quantum.per(padding)       pure: steps in a quantum
    Quantum.steps(n)           pure: the whole number of steps nearest to n dp; what is there at all never becomes nothing
    Quantum.dp(n, step, padding)        pure: n dp in pixels
    Quantum.fit(length, step, padding)  pure: how many whole quanta fit, and the pixels that are left
    Quantum.whole(step, width, padding) pure: a little smaller where one more column of programs fits then
    Quantum.square(room, count, step, padding) pure: the square of a key: its q in pixels and how many of them
    Quantum.edges(units, n)    pure: where the keys of a row begin and end, in whole q
    Quantum.px(), padding(), scale(n), rows(n), around(px)    on this screen, now
    Quantum.set{ step = pixels, padding = steps }             another zoom or padding, seen at once
    Quantum.least(), standard()                               the smallest step that program Size offers, the step without a chosen zoom

Programs write Style.q(n), Style.pad() and Style.dp(n) (apps/kos/winstyle.lua). Test: tools/corridor/quantum_test.lua
]]

local Quantum = { STEP = 4, CONTENT = 8, LINE = 3, GAP = 16, KEY = 2, PADDINGS = { 1, 2, 3, 0 } }

function Quantum.per(padding) return Quantum.CONTENT + 2 * (padding or Quantum.PADDINGS[1]) end

function Quantum.steps(n)
    local s = math.floor(math.abs(n) / Quantum.STEP + 0.5)
    if s == 0 and n ~= 0 then s = 1 end
    return n < 0 and -s or s
end

function Quantum.dp(n, step, padding)
    local a = math.abs(n)
    if n ~= 0 and a <= Quantum.LINE then
        local line = math.max(1, math.floor(a * step / Quantum.STEP + 0.5))
        return n < 0 and -line or line
    end
    return Quantum.steps(n) * step * (a <= Quantum.GAP and padding or 1)
end

function Quantum.fit(length, step, padding)
    local q = Quantum.per(padding) * step
    return math.max(0, math.floor(length / q)), length % q
end

---------------------------------------------------------------- on this screen

local function setting(name) return G_reader_settings and G_reader_settings:readSetting(name) end

function Quantum.padding()
    local want = setting("kos_padding")
    for _i, p in ipairs(Quantum.PADDINGS) do if p == want then return p end end
    return Quantum.PADDINGS[1]
end

--- Pure: the step that makes a screen of this width hold two more quanta, a whole column of programs, when only a little is missing.
-- `step` may be a fraction; the answer is at most a tenth smaller, otherwise the nearest whole one.
function Quantum.whole(step, width, padding)
    local column = 2 * Quantum.per(padding)
    local columns = math.ceil(width / (column * step))
    local fits = math.floor(width / (column * columns))
    if fits >= 0.9 * step then return math.max(1, math.min(fits, math.floor(step + 0.5))) end
    return math.max(1, math.floor(step + 0.5))
end

--- Pure: a key is a square of up to KEY quanta (masih, 2026-12-29: every key is a multiple of one length q, and a larger q gives a
-- larger square); as many beside each other as `count` says fit into `room`. q is the step; it is up to a quarter smaller only where
-- whole ones would leave more than a few hundredths of the row empty. -> q in pixels, n: the key is n q wide
function Quantum.square(room, count, step, padding)
    local want, best, best_q, n = math.min(Quantum.KEY * Quantum.per(padding) * step, room / count), 0, 1, 0
    for q = math.max(1, step), 1, -1 do
        if best >= 0.94 * want or best > 0 and q < 0.75 * step then break end
        local k = math.floor(want / q + 1e-6)
        if k * q > best then best, best_q, n = k * q, q, k end
    end
    return best_q, math.max(1, n)
end

--- Pure: the widths of a row's keys in whole q. `units`: how many keys wide each one is (1, 1.5, …), `n`: q in a whole key.
-- The edges are cut to whole q, not the widths: so nothing adds up, and no key is more than one q off.
function Quantum.edges(units, n)
    local out, sum, at = {}, 0, 0
    for i, u in ipairs(units) do
        sum = sum + u
        local edge = math.max(at + 1, math.floor(sum * n + 1e-6))
        out[i], at = edge - at, edge
    end
    return out
end

--- A step in pixels. A zoom that the user chose is kept exactly.
function Quantum.px()
    local screen = require("device").screen
    local bb = screen.full_bb or screen.bb or screen -- the whole screen, also while a keyboard is docked or a window builds its content (subscreen.lua)
    -- of a large number, because the screen rounds up
    local step = screen:scaleBySize(100 * Quantum.STEP) / 100
    if setting("kos_ui_scale") then return math.max(1, math.floor(step + 0.5)) end
    return Quantum.whole(step, math.min(bb:getWidth(), bb:getHeight()), Quantum.padding())
end

--- n dp, in whole steps.
function Quantum.scale(n) return Quantum.dp(n, Quantum.px(), Quantum.padding()) end
--- The same for the size of a thing (an icon, a round corner), however small: the padding does not change it.
function Quantum.size(n) return Quantum.steps(n) * Quantum.px() end
--- n quanta: n rows.
function Quantum.rows(n) return n * Quantum.per(Quantum.padding()) * Quantum.px() end
--- The whole number of quanta that has room for so many pixels with their padding, in pixels.
function Quantum.around(px)
    return Quantum.rows(math.max(1, math.ceil((px + 2 * Quantum.padding() * Quantum.px()) / Quantum.rows(1) - 0.001)))
end

--- A step in pixels, a fraction, at the size that the system itself has.
local function at100()
    local Scaling = require("apps/kos/scaling")
    return Scaling.factor(require("device").screen) / Scaling.uiPercent() * 100 * Quantum.STEP
end

--- The step in pixels as long as the user has chosen no zoom: the way back to it always stays open.
function Quantum.standard()
    local screen = require("device").screen
    local bb = screen.full_bb or screen.bb or screen
    return Quantum.whole(at100(), math.min(bb:getWidth(), bb:getHeight()), Quantum.padding())
end

--- The smallest step a user may choose, in pixels (Scaling.LEAST).
function Quantum.least()
    return math.max(1, math.ceil(at100() * require("apps/kos/scaling").leastPercent() / 100 - 0.001))
end

--- The zoom is the interface size (kos_ui_scale), said in pixels of a step.
function Quantum.set(o)
    if o.step then
        G_reader_settings:saveSetting("kos_ui_scale", math.max(Quantum.least(), o.step) / at100() * 100)
    end
    if o.padding then G_reader_settings:saveSetting("kos_padding", o.padding ~= Quantum.PADDINGS[1] and o.padding or nil) end
    local Workspace = package.loaded["apps/kos/workspace"]
    for _i, pane in ipairs(Workspace and Workspace.instance and Workspace.instance.floats or {}) do -- windows are measured anew
        if pane.fit then pane.fit_fresh, pane.rescaled = 1, true end
    end
    require("apps/kos/scaling").apply(require("device"))
    require("apps/kos/theme").publish() -- web programs and Android's screens follow
end

return Quantum
