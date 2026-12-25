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
        actions = { { text =, callback = function(sim, set, stop) end } }, -- optional: more buttons; set(new_sim) shows another one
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
local VerticalGroup = require("ui/widget/verticalgroup")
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
    local face = Font:getFace("smallinfofont")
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

    local function build(win, width, height)
        local rows = {{
            { text = state.playing and _("Pause") or _("Play"), callback = function() setPlaying(not state.playing) end },
            { text = _("Step"), callback = function() pcall(o.step or o.advance, state.sim) win:refresh() end },
            { text = _("Reset"), callback = function()
                if o.played then setPlaying(false) end
                state.sim = o.make()
                win:refresh()
            end },
        }, {
            { text = state.params and _("Formulas") or _("Parameters"), enabled = o.params ~= nil,
                callback = function() showParams(not state.params) end },
            { text = _("LaTeX source"), enabled = o.export ~= nil, callback = function()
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
        if width >= Screen:scaleBySize(560) then -- one row is enough
            for _i, b in ipairs(table.remove(rows)) do table.insert(rows[1], b) end
        end
        if o.actions then
            local more = {}
            for i, a in ipairs(o.actions) do
                more[i] = { text = a.text, callback = function()
                    a.callback(state.sim, function(sim) state.sim = sim window:refresh() end, function() setPlaying(false) end)
                end }
            end
            table.insert(rows, more)
        end
        local buttons = ButtonTable:new{ buttons = rows, width = width, show_parent = win }
        local scene_h, panel = math.floor(height * 0.5), nil
        if state.params then -- the picture gets what the controls leave, at least a third
            local room = height - buttons:getSize().h
            panel = controls(win, width, math.floor(room * 2 / 3))
            scene_h = room - panel:getSize().h
        end
        local face = Font:getFace("infont", 15)
        local group = VerticalGroup:new{ align = "left" }
        local ok, scene = pcall(o.scene, state.sim)
        if ok and scene then
            state.picture = SceneWidget:new{ scene = scene, dimen = Geom:new{ w = width, h = scene_h } }
            table.insert(group, state.picture)
        else
            table.insert(group, TextWidget:new{ text = tostring(scene), face = face, max_width = width })
        end
        if panel then
            table.insert(group, panel)
            table.insert(group, buttons)
            return group
        end
        if o.zoom then
            local okz, scale = pcall(o.zoom, state.sim)
            local Phase = require("apps/kos/phase")
            local decade, p = Phase.zoom(okz and scale or nil)
            if decade then
                table.insert(group, TextWidget:new{ face = face, max_width = width,
                    text = string.format("zoom 10^%d · %s  %s", decade, Phase.describe(p), Phase.ring(p, 11)) })
            end
        end
        local okf, formulas = pcall(o.formulas, state.sim)
        for _i, tex in ipairs(okf and formulas or {}) do
            table.insert(group, TextWidget:new{ text = LatexArt.unicode(tex), face = face, max_width = width })
        end
        table.insert(group, buttons)
        return group
    end

    window = AppWindow:open{
        title = o.title,
        build = build,
        on_close = function() if state.playing then setPlaying(false) end end,
    }
    return window
end

return SimWindow
