-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Pendulums: N point-mass pendulums on rigid rods (exact equations, RK4 steps).
The picture is a LaTeX-art scene (apps/kos/latexart); each frame also lists its own formulas.
]]
local Controls = require("apps/kos/ui/controls")
local LatexArt = require("apps/kos/latexart")
local Physlab = require("apps/kos/physlab")
local SimWindow = require("apps/kos/simwindow")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Pendulums = WidgetContainer:extend{ name = "pendulums", is_doc_only = false }

local cfg = { n = 3, length = 1.0, mass = 1.0, g = 9.81, angle = 120 }
local MOST, TRAIL = 0.024, 1.44 -- seconds: the most that passes in one picture (e-ink shows few), and how long the path is

local function make()
    local lengths, masses, angles = {}, {}, {}
    for i = 1, cfg.n do
        lengths[i] = cfg.length
        masses[i] = cfg.mass
        angles[i] = math.rad(cfg.angle) + 0.002 * i -- a tiny difference: this is where chaos shows
    end
    return Physlab.pendulum.new{ n = cfg.n, lengths = lengths, masses = masses, angles = angles, g = cfg.g }
end

local function scene(p)
    local reach = 0
    for i = 1, p.n do reach = reach + p.l[i] end
    reach = reach * 1.1
    local S = LatexArt.scene{ xmin = -reach, xmax = reach, ymin = -reach, ymax = reach, equal = true }
    S:rect(-0.1 * reach, 0, 0.2 * reach, 0.03 * reach, { fill = true })
    local px, py = 0, 0
    local pos = p:positions()
    for i = 1, p.n do
        S:line(px, py, pos[i][1], pos[i][2], { width = 2, gray = 0.25 })
        px, py = pos[i][1], pos[i][2]
    end
    for i = 1, p.n do
        S:circle(pos[i][1], pos[i][2], 0.04 * reach * (1 + 0.4 * p.m[i] / (p.m[1])), { fill = true, gray = i == p.n and 0 or 0.35 })
    end
    S:dot(0, 0)
    -- the last bob's path (a few recent positions) shows the chaos
    if p.trail and #p.trail > 1 then S:path(p.trail, { gray = 0.6 }) end
    return S
end

--- How much faster than real time it is shown: under a black hole's gravity a swing takes microseconds.
local function pace()
    local swing = 2 * math.pi * math.sqrt(cfg.length / cfg.g)
    return swing > 12 and swing / 4 or swing < 0.4 and swing / 2 or 1, swing
end

local function advance(p, dt)
    dt = math.min(dt, MOST)
    local fast, swing = pace()
    local steps = math.ceil(dt * fast / (swing / 300 / math.sqrt(p.n)))
    for _i = 1, steps do p:step(dt * fast / steps) end
    p.trail = p.trail or {} -- a place for each frame, also for those that nobody saw
    local last = p:positions()[p.n]
    table.insert(p.trail, { last[1], last[2] })
    if #p.trail > TRAIL / dt then table.remove(p.trail, 1) end
end

local params = {
    { key = "n", name = _("Pendulums in a chain"), options = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 } },
    { key = "angle", name = _("Start angle"), unit = "°", type = "angle", zero = 90, dir = -1 }, -- 0 = straight down
    { key = "length", name = _("Each rod"), unit = "m", open = true, from = 0.1, to = 100 },
    { key = "mass", name = _("Each weight"), unit = "kg", open = true, from = 0.01, to = 1000 },
    { key = "g", name = _("Gravity"), unit = "m/s²", presets = Controls.GRAVITY },
}

--- The number and the angle start again; the others act on the pendulums as they swing.
local function changed(p, key)
    if key == "n" or key == "angle" then return make() end
    p.g, p.trail = cfg.g, nil
    for i = 1, p.n do p.l[i], p.m[i] = cfg.length, cfg.mass end
end

local function formulas(p)
    local lines = p:formulas()
    local fast = pace()
    if fast ~= 1 then
        table.insert(lines, 1, fast < 1 and ("shown %.3g times slower"):format(1 / fast) or ("shown %.3g times faster"):format(fast))
    end
    return lines
end

function Pendulums:launchApp()
    SimWindow.open{
        id = "pendulums",
        title = _("Pendulums"),
        make = make,
        advance = advance,
        scene = scene,
        formulas = formulas,
        params = params, values = cfg, changed = changed,
        export = function(p) return LatexArt.tikz(scene(p)) end,
    }
end

return Pendulums
