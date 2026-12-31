-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
N bodies: gravity between three or more masses (apps/kos/nbody.lua), as a LaTeX-art picture with the formulas of each frame.
The screen is the one of all simulations (apps/kos/simwindow.lua): the picture at y[1], the buttons at y[-1].
]]
local LatexArt = require("apps/kos/latexart")
local NBody = require("apps/kos/nbody")
local SimWindow = require("apps/kos/simwindow")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Bodies = WidgetContainer:extend{ name = "bodies", is_doc_only = false }

local STARTS = { _("Figure of eight"), _("Triangle"), _("Masses 3, 4, 5"), _("Inner planets"), _("Cloud") }
local KEYS = { "eight", "triangle", "burrau", "planets", "cloud" }
local cfg = { start = STARTS[1], n = 3, heavy = 1, fast = 1, pace = 1 }
local TRAIL, MARK = 160, 1 / 12 -- so many points, one after each MARK of a second

local function key()
    for i, name in ipairs(STARTS) do if name == cfg.start then return KEYS[i] end end
end

local function make()
    local s = NBody.start(key(), { n = cfg.n, heavy = cfg.heavy, fast = cfg.fast })
    if key() ~= "cloud" then cfg.n = s.n end
    s.view, s.trails = s.reach * 1.25, {}
    for i = 1, s.n do s.trails[i] = { { s.x[i], s.y[i] } } end
    return s
end

local function advance(s, dt)
    s.behind = not s:advance(s.pace * cfg.pace * dt / MARK)
    s.since = (s.since or MARK) + dt
    local mark = s.since > MARK - 1e-9
    if mark then s.since = 0 end
    local far = 0
    for i = 1, s.n do
        local trail = s.trails[i]
        trail[mark and #trail + 1 or #trail] = { s.x[i], s.y[i] } -- between two marks the last point goes along with the body
        if #trail > TRAIL then table.remove(trail, 1) end
        far = math.max(far, math.sqrt(s.x[i] ^ 2 + s.y[i] ^ 2))
    end
    -- who is thrown out is followed for a while; then the picture stays with the others
    local want = math.max(s.reach * 1.25, math.min(far * 1.15, s.reach * 5))
    s.view = s.view + (want - s.view) * (1 - 0.85 ^ (dt / MARK))
end

local function scene(s)
    local v = s.view
    local S = LatexArt.scene{ xmin = -v, xmax = v, ymin = -v, ymax = v, equal = true }
    local most = 0
    for i = 1, s.n do most = math.max(most, s.m[i]) end
    for i = 1, s.n do
        if #s.trails[i] > 1 then S:path(s.trails[i], { gray = 0.45 + 0.3 * ((i - 1) % 3) / 2 }) end
    end
    for i = 1, s.n do
        local r = v * (0.014 + 0.03 * (s.m[i] / most) ^ (1 / 3)) -- a ball of the same stuff
        S:circle(s.x[i], s.y[i], r, { fill = true })
        if s.n <= 5 then S:text(s.x[i] + r + 0.05 * v, s.y[i] + r + 0.05 * v, "$" .. i .. "$") end
    end
    return S
end

local params = {
    { key = "start", name = _("Beginning"), options = STARTS },
    { key = "n", name = _("Bodies"), options = { 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 } },
    { key = "heavy", name = _("First body, times its mass"), open = true, from = 0.1, to = 10, min = 0.001, max = 1000 },
    { key = "fast", name = _("All speeds, times"), min = 0, max = 2, step = 0.01 },
    { key = "pace", name = _("Speed of time, times"), open = true, from = 0.1, to = 10, min = 0.01, max = 20 },
}

local function changed(_s, what)
    if what == "pace" then return end
    if what == "n" then cfg.start = STARTS[5] end -- another number of bodies: only the cloud has any number
    return make()
end

local function formulas(s)
    local lines = s:formulas()
    if s.behind then lines[#lines + 1] = "\\mathrm{two bodies are so close that the picture is behind the clock}" end
    return lines
end

function Bodies:launchApp()
    SimWindow.open{
        id = "bodies",
        title = _("N bodies"),
        make = make, advance = advance, scene = scene, formulas = formulas,
        params = params, values = cfg, changed = changed,
        export = function(s) return LatexArt.tikz(scene(s)) end,
        paper = 12,
    }
end

return Bodies
