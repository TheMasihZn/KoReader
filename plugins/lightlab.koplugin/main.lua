-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Light lab: photons through one or two slits (Young's experiment).
Every frame adds a few photons, each landing where chance and the intensity formula say.
The picture is a LaTeX-art scene; the formulas under it describe that very frame, including
the entropy of the pattern so far.
]]
local LatexArt = require("apps/kos/latexart")
local Physlab = require("apps/kos/physlab")
local SimWindow = require("apps/kos/simwindow")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local LightLab = WidgetContainer:extend{ name = "lightlab", is_doc_only = false }

local cfg = { slits = 2, wavelength_nm = 500, separation_um = 20, width_um = 5, distance_m = 1.0, per_second = 120 }

local function make()
    return Physlab.slits.new{
        slits = cfg.slits, wavelength = cfg.wavelength_nm * 1e-9, separation = cfg.separation_um * 1e-6,
        width = cfg.width_um * 1e-6, distance = cfg.distance_m,
    }
end

local function scene(s)
    local S = LatexArt.scene{ xmin = -1, xmax = 1, ymin = 0, ymax = 1.08 }
    -- left: the barrier with its slit(s); right: the screen's histogram
    S:line(-0.9, 0.05, -0.9, 0.95, { width = 1, gray = 0.5 })
    S:text(-0.82, 1.02, "$\\mathrm{source}$")
    S:line(-0.45, 0.05, -0.45, 0.42, { width = 4 })
    S:line(-0.45, 0.58, -0.45, 0.95, { width = 4 })
    if s.slits == 2 then
        S:line(-0.45, 0.47, -0.45, 0.53, { width = 4 })
        S:line(-0.9, 0.5, -0.45, 0.46, { width = 1, gray = 0.7 })
        S:line(-0.9, 0.5, -0.45, 0.54, { width = 1, gray = 0.7 })
    else
        S:line(-0.9, 0.5, -0.45, 0.5, { width = 1, gray = 0.7 })
    end
    S:text(-0.4, 1.02, s.slits == 2 and "$\\mathrm{two\\ slits}$" or "$\\mathrm{one\\ slit}$")
    S:line(0.2, 0.05, 0.2, 0.95, { width = 2 })
    local peak = 1
    for i = 1, s.bins do if s.counts[i] > peak then peak = s.counts[i] end end
    local bin_h = 0.9 / s.bins
    for i = 1, s.bins do
        local c = s.counts[i]
        if c > 0 then
            local y = 0.05 + (i - 1) * bin_h
            S:rect(0.2, y, 0.75 * c / peak, bin_h * 0.9, { fill = true, gray = 0.2 })
        end
    end
    return S
end

local function advance(s, dt)
    local due = (s.due or 0) + cfg.per_second * dt -- a part of a photon waits for the next picture
    s.due = due % 1
    s:addPhotons(math.floor(due))
end

local function step(s, frame) -- 40 photons, or one picture when that is more
    local want = s.total + 40
    repeat frame() until s.total >= want
end

local params = {
    { key = "slits", name = _("Slits"), options = { 1, 2 } },
    { key = "wavelength_nm", name = _("Wavelength"), unit = "nm", min = 100, max = 1500, step = 5 },
    { key = "separation_um", name = _("Between the slits"), unit = "µm", open = true, from = 1, to = 1000, min = 0.5 },
    { key = "width_um", name = _("Slit width"), unit = "µm", open = true, from = 1, to = 100, min = 0.5 },
    { key = "distance_m", name = _("Distance to the screen"), unit = "m", open = true, from = 0.1, to = 100, min = 0.05 },
    { key = "per_second", name = _("Photons per second"), open = true, from = 1, to = 10000, min = 1, max = 20000 },
}

local function changed(_s, key)
    if key == "per_second" then return end
    if cfg.slits == 2 and cfg.width_um > cfg.separation_um then -- two slits can't overlap: the one that moves pushes the other
        if key == "width_um" then cfg.separation_um = cfg.width_um else cfg.width_um = cfg.separation_um end
    end
    return make()
end

function LightLab:launchApp()
    local win
    win = SimWindow.open{
        id = "lightlab",
        title = _("Light lab"),
        make = make,
        advance = advance, step = step,
        scene = scene,
        formulas = function(s) return s:formulas() end,
        params = params, values = cfg, changed = changed,
        export = function(s) return LatexArt.tikz(scene(s)) end,
        paper = 3,
        actions = { { text = _("Entropy frames, one by one"), callback = function(_s, _set, stop)
            stop()
            local EntropyFrames = require("apps/kos/entropyframes")
            local s, states = make(), {}
            for k = 1, 60 do -- the same experiment from its first photons on
                s:addPhotons(40)
                states[k] = { unpack(s.counts) }
            end
            EntropyFrames.show(EntropyFrames.chain(states), "lightlab", ("light through %d slit%s"):format(cfg.slits, cfg.slits == 1 and "" or "s"), win)
        end } },
    }
end

return LightLab
