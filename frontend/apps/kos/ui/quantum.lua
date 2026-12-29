--[[--
The quantum: one length, and everything in UniOS takes a whole number of it (masih, 2026-12-29).

    One quantum is the height of a row of a menu WITH its padding. A part of n quanta takes n rows of the page: a row of a list
    1, Search 2, a program with its name 2. It is a pitch, so rows are stacked without anything between them.
    The interface scale makes the quantum larger or smaller; with a smaller one more of them fit on the page.

    Inside a quantum everything is measured in steps. A quantum has Quantum.STEPS steps, its padding is one step on each side,
    so two parts are never closer than two steps. A step is a whole number of pixels, at least one: every edge lies exactly
    on a pixel, and n quanta are exactly n times one quantum.

    Quantum.STEP, STEPS        a step in dp at 100 %, steps in a quantum: the only two numbers
    Quantum.steps(n)           pure: the whole number of steps nearest to n dp; what is there at all never becomes nothing
    Quantum.dp(n, step)        pure: n dp in pixels as whole steps. Up to 2 dp is the thickness of a line, no distance: it stays
    Quantum.fit(length, step)  pure: how many whole quanta fit, and the pixels that are left
    Quantum.whole(step, width) pure: a little smaller where one more column of programs fits then
    Quantum.px()               a step on this screen now, in pixels

Programs write Style.q(n), Style.pad() and Style.dp(n) (apps/kos/winstyle.lua). Test: tools/corridor/quantum_test.lua
]]

local Quantum = { STEP = 4, STEPS = 10, LINE = 2 }

function Quantum.steps(n)
    local s = math.floor(math.abs(n) / Quantum.STEP + 0.5)
    if s == 0 and n ~= 0 then s = 1 end
    return n < 0 and -s or s
end

function Quantum.dp(n, step)
    if n ~= 0 and math.abs(n) <= Quantum.LINE then
        local line = math.max(1, math.floor(math.abs(n) * step / Quantum.STEP + 0.5))
        return n < 0 and -line or line
    end
    return Quantum.steps(n) * step
end

function Quantum.fit(length, step)
    local q = Quantum.STEPS * step
    return math.max(0, math.floor(length / q)), length % q
end

--- Pure: the step that makes a screen of this width hold two more quanta, a whole column of programs, when only a little is missing.
-- `step` may be a fraction; the answer is at most a tenth smaller, otherwise the nearest whole one.
function Quantum.whole(step, width)
    local columns = math.ceil(width / (2 * Quantum.STEPS * step))
    local fits = math.floor(width / (2 * Quantum.STEPS * columns))
    if fits >= 0.9 * step then return math.max(1, math.min(fits, math.floor(step + 0.5))) end
    return math.max(1, math.floor(step + 0.5))
end

function Quantum.px()
    local screen = require("device").screen
    local bb = screen.full_bb or screen -- the whole screen, also while a keyboard is docked
    -- of a large number, because the screen rounds up
    return Quantum.whole(screen:scaleBySize(100 * Quantum.STEP) / 100, math.min(bb:getWidth(), bb:getHeight()))
end

return Quantum
