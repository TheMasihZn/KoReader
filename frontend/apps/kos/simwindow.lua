--[[--
Simulation window: a picture drawn from a LaTeX-art scene, the formulas of the current frame
underneath, and Play / Step / Reset / Parameters / LaTeX buttons.

    SimWindow.open{
        title = "Pendulums",
        make = function() return sim end,              -- a fresh simulation (also on Reset)
        advance = function(sim) end,                   -- one frame
        scene = function(sim) return LatexArt scene end,
        formulas = function(sim) return { "tex", ... } end,
        params = specs, values = cfg,                  -- optional: what can be set, for apps/kos/ui/controls.lua
        changed = function(sim, key) return new_sim end, -- after each change; returns a new sim to start again with
        fps = 4,                                       -- e-ink friendly
        export = function(sim) return tex source end,  -- optional: LaTeX source of this frame
        zoom = function(sim) return scale end,         -- optional: the zoom of the picture (1 = natural size)
        step = function(sim) end,                      -- optional: what "Step" does, when it is not one frame
        played = function(sim, on) end,                -- optional: Play or Pause was pressed, or the window closed (on = false)
        actions = { { text =, means = "open", callback = function(sim, set, stop) end } }, -- optional: more buttons; means: apps/kos/iconmeanings.lua; set(new_sim) shows another one
    }

"Parameters" shows the controls in place of the formulas; the picture goes on and follows every change.

With `zoom`, a line under the picture says which zoom level the simulation is at, as a decade and a phase on
that decade's cycle (apps/kos/phase.lua): "zoom 10^2 · φ = 0.40  t₀ ───●──── t₋₀".

A frame is one step of the simulation: the picture and the formulas always describe the same frame.
]]

local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local LatexArt = require("apps/kos/latexart")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local _ = require("gettext")

local SimWindow = {}

local Screen = require("device").screen

local SceneWidget = Widget:extend{ scene = nil, formulas_face = nil }

function SceneWidget:getSize() return self.dimen end

function SceneWidget:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)
    bb:paintBorder(x, y, self.dimen.w, self.dimen.h, 1, Blitbuffer.Color8(0xA0))
    -- the letters shrink with a low picture, so that they do not lie on the curves
    local size = math.max(11, math.min(22, math.floor(self.dimen.h / Screen:scaleBySize(100) * 8)))
    local face = Font:getFace("smallinfofont", size)
    LatexArt.paint(self.scene, bb, x, y, self.dimen.w, self.dimen.h, Blitbuffer, function(b, tx, ty, text)
        local tw = TextWidget:new{ text = text, face = face }
        tw:paintTo(b, math.floor(tx - tw:getSize().w / 2), math.floor(ty - tw:getSize().h / 2))
        tw:free()
    end)
end

function SimWindow.open(o)
    local state = { sim = o.make(), playing = false }
    local window

    local function showParams(on)
        state.params = on
        window:refresh()
    end

    local function tick()
        if not state.playing or not window or window.closed then return end
        pcall(o.advance, state.sim)
        window:refresh()
        UIManager:scheduleIn(1 / (o.fps or 4), tick)
    end

    local function setPlaying(on)
        if o.played and on ~= state.playing then pcall(o.played, state.sim, on) end
        state.playing = on
        if on then UIManager:scheduleIn(0.05, tick) end
        if not window.closed then window:refresh() end
    end

    --- The controls, one panel for the whole life of the window: a finger can be on it while the picture is redrawn.
    local function controls(win, width, height)
        if state.panel then
            state.panel:setWidth(width, height)
        else
            state.panel = require("apps/kos/ui/controls").new{
                width = width, height = height, specs = o.params, state = o.values, show_parent = win,
                changed = function(key)
                    local ok, new_sim = pcall(o.changed, state.sim, key)
                    if ok and new_sim then state.sim = new_sim end
                    local okp, new_scene = pcall(o.scene, state.sim)
                    if okp and state.picture then
                        state.picture.scene = new_scene
                        UIManager:setDirty(win, "ui", state.picture.dimen)
                    end
                end,
            }
        end
        state.panel.show_parent = win
        return state.panel
    end

    -- Rows counted from both ends (apps/kos/ui/place.lua): the picture is y[1], the buttons are y[-1], the last thing that fits.
    local function build(win, width, height)
        local rows = {{
            { text = state.playing and _("Pause") or _("Play"), means = state.playing and "pause" or "play",
                callback = function() setPlaying(not state.playing) end },
            { text = _("Step"), means = "step", callback = function() pcall(o.step or o.advance, state.sim) win:refresh() end },
            { text = _("Reset"), means = "reset", callback = function()
                if o.played then setPlaying(false) end
                state.sim = o.make()
                win:refresh()
            end },
        }, {
            { text = state.params and _("Formulas") or _("Parameters"), means = state.params and "formulas" or "parameters",
                enabled = o.params ~= nil, callback = function() showParams(not state.params) end },
            { text = _("LaTeX source"), means = "latex source", enabled = o.export ~= nil, callback = function()
                setPlaying(false)
                local InfoMessage = require("ui/widget/infomessage")
                local path = require("datastorage"):getDataDir() .. "/" .. (o.title or "frame"):lower():gsub("%W", "") .. "-frame.tex"
                local f = io.open(path, "w")
                if f then
                    f:write("\\documentclass{standalone}\n\\usepackage{tikz}\n\\begin{document}\n", o.export(state.sim), "\n\\end{document}\n")
                    f:close()
                    UIManager:show(InfoMessage:new{ text = _("Saved this frame as LaTeX:\n") .. path })
                end
            end },
        }}
        if width >= Screen:scaleBySize(700) then -- one row is enough
            for _i, b in ipairs(table.remove(rows)) do table.insert(rows[1], b) end
        end
        if o.actions then
            local more = {}
            for i, a in ipairs(o.actions) do
                more[i] = { text = a.text, means = a.means == nil or a.means, callback = function()
                    a.callback(state.sim, function(sim) state.sim = sim window:refresh() end, function() setPlaying(false) end)
                end }
            end
            table.insert(rows, more)
        end
        local buttons = ButtonTable:new{ buttons = rows, width = width, show_parent = win }
        local face = Font:getFace("infont", 15)
        local function line(text) -- a long one goes on below instead of being cut
            local t = TextWidget:new{ text = text, face = face, max_width = width }
            if not t:isTruncated() then return t end
            t:free()
            return require("ui/widget/textboxwidget"):new{ text = text, face = face, width = width }
        end
        local y = { [-1] = buttons }
        local ok, scene = pcall(o.scene, state.sim)
        y[1] = ok and scene and { rest = state.params and 0.3 or 0.4, function(w, h)
            state.picture = SceneWidget:new{ scene = scene, dimen = Geom:new{ w = w, h = h } }
            return state.picture
        end } or line(tostring(scene))
        if state.params then -- the picture gets what the controls leave, at least 0.3
            y[2] = controls(win, width, math.floor(height * 0.7) - buttons:getSize().h - Screen:scaleBySize(14))
            return { y = y }
        end
        if o.zoom then
            local okz, scale = pcall(o.zoom, state.sim)
            local Phase = require("apps/kos/phase")
            local decade, p = Phase.zoom(okz and scale or nil)
            if decade then
                y[2] = line(string.format("zoom 10^%d · %s  %s", decade, Phase.describe(p), Phase.ring(p, 11)))
            end
        end
        local okf, formulas = pcall(o.formulas, state.sim)
        for i, tex in ipairs(okf and formulas or {}) do y[2 + i] = line(LatexArt.unicode(tex)) end
        return { y = y, gap = Screen:scaleBySize(3) }
    end

    window = AppWindow:open{
        title = o.title,
        build = build,
        on_close = function() if state.playing then setPlaying(false) end end,
    }
    return window
end

return SimWindow
