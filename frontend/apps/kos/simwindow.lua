-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Simulation window: a picture drawn from a LaTeX-art scene, the formulas of the current frame
underneath, and Play / Step / Reset / Parameters / LaTeX buttons.

    SimWindow.open{
        title = "Pendulums",
        make = function() return sim end,              -- a fresh simulation (also on Reset)
        advance = function(sim) end,                   -- one frame
        scene = function(sim) return LatexArt scene end, -- or { paint = function(bb, x, y, w, h) end }
        formulas = function(sim) return { "tex", ... } end,
        id = "pendulums",                              -- optional: under this name everything is kept, and the next opening goes on from there
        fresh = true,                                  -- optional: this time not (a file was opened)
        keep = function(sim) return data end,          -- optional: what to keep, when the simulation isn't plain data (apps/kos/keptstate.lua)
        again = function(sim, data) end,               -- optional: puts that back into a fresh simulation
        before = function(record) end,                 -- optional: before the kept settings are taken over
        params = specs, values = cfg,                  -- optional: what can be set, for apps/kos/ui/controls.lua
        changed = function(sim, key) return new_sim, other end, -- after each change; returns a new sim to start again with; other = true: `params`
                                                       -- holds other controls now
        fps = 4,                                       -- e-ink friendly
        time = {                                       -- optional: a time of its own, for the control for time (apps/kos/ui/timebar.lua)
            now = function(sim) return t end, length = function(sim) return seconds end,
            go = function(sim, t, last) return sim or nil end, -- nil: the same one; last: the finger has left
            say = function(t, length) return text end, whole = true },
        export = function(sim) return tex source end,  -- optional: LaTeX source of this frame
        zoom = function(sim) return scale end,         -- optional: the zoom of the picture (1 = natural size)
        step = function(sim) end,                      -- optional: what "Step" does, when it is not one frame
        touch = function(sim, what, x, y, x0, y0) end, -- optional: a finger on the picture: "tap", "move" or "up"; pixels from its corner, where it is and
                                                       -- where it came down. true: the picture is drawn again
        played = function(sim, on) end,                -- optional: Play or Pause was pressed, or the window closed (on = false)
        actions = { { text =, means = "open", callback = function(sim, set, stop) end } }, -- optional: more buttons; means: apps/kos/iconmeanings.lua; set(new_sim) shows another one
    }

The control for time lies on the page at the right: up is before, down is after. Without `time` it counts the frames since the start,
and a frame that was seen can be seen again: SimWindow keeps the states (TimeBar.History). It has no last frame: a frame nobody saw yet is computed
from the last one, a little at a time, so that the page never stands still; Step, Play or Pause, Reset and another touch end that.

"Parameters" shows the controls in place of the formulas; the picture goes on and follows every change.

With `zoom`, a line under the picture says which zoom level the simulation is at, as a decade and a phase on
that decade's cycle (apps/kos/phase.lua): "zoom 10^2 · φ = 0.40  t₀ ───●──── t₋₀".

A frame is one step of the simulation: the picture and the formulas always describe the same frame.
]]

local Quantum = require("apps/kos/ui/quantum")
local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Kept = require("apps/kos/keptstate")
local LatexArt = require("apps/kos/latexart")
local TextWidget = require("ui/widget/textwidget")
local TimeBar = require("apps/kos/ui/timebar")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")
local _ = require("gettext")

local SimWindow = {}

local Screen = require("device").screen

local SceneWidget = InputContainer:extend{ scene = nil, formulas_face = nil, touch = nil }

-- a quick or winding way of the finger ends as a swipe
local FINGER = { touch = "down", tap = "tap", pan = "move", hold_pan = "move", pan_release = "up", hold_release = "up", swipe = "up", multiswipe = "up" }

function SceneWidget:init()
    if not self.touch then return end
    local everywhere = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } -- a finger may leave the picture on its way
    for ges, what in pairs(FINGER) do
        self.ges_events["Finger" .. ges] = { GestureRange:new{ ges = ges, range = everywhere }, event = "Finger", args = what }
    end
end

function SceneWidget:onFinger(what, ges) return self.touch(what, ges.end_pos or ges.pos, self.dimen) end

function SceneWidget:getSize() return self.dimen end

function SceneWidget:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)
    if self.scene.paint then return self.scene.paint(bb, x, y, self.dimen.w, self.dimen.h) end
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
    local record = o.id and not o.fresh and Kept.load(o.id) or nil
    local state = { sim = Kept.start(o, record), playing = false, params = record and record.panel and o.params and true or nil }
    local window

    --- Kept half a second after a change, every ten seconds while it plays, and when the window or UniOS closes.
    local function keep()
        UIManager:unschedule(keep)
        state.kept = os.time()
        if not o.id or state.left then return end
        local now = Kept.leave(o, state.sim)
        now.panel, now.playing = state.params and true or false, state.playing
        local ok, done = pcall(Kept.save, o.id, now)
        if not ok or not done then logger.warn("SimWindow: not kept", o.id, done) end
    end
    local function keepSoon()
        UIManager:unschedule(keep)
        UIManager:scheduleIn(0.5, keep)
    end

    local bar -- the control for time
    --- Kept here and not in the picture, which is a new one after each frame. What begins on the control for time is not for the picture.
    local function finger(what, pos, box)
        if what == "down" or state.down == nil then
            local r = bar and bar:rectNow()
            local free = not (r and pos.x >= bar.dimen.x + r.x and pos.x < bar.dimen.x + r.x + r.w and pos.y >= bar.dimen.y + r.y and pos.y < bar.dimen.y + r.y + r.h)
            state.down = free and pos:intersectWith(box) and { pos.x, pos.y } or false
            if what == "down" then return false end
        end
        local down = state.down
        if what ~= "move" then state.down = nil end
        if not down then return false end
        local ok, drawn = pcall(o.touch, state.sim, what, pos.x - box.x, pos.y - box.y, down[1] - box.x, down[2] - box.y)
        if not ok then logger.warn("SimWindow: touch", drawn) end
        if ok and drawn then
            UIManager:setDirty(window, "ui", box)
            keepSoon()
        end
        return true
    end

    --- The past begins here: at the opening, after Reset, a changed setting or another file.
    local function begin()
        if o.time then return end
        state.goal = nil
        state.past = TimeBar.History.new({
            keep = o.keep or Kept.pack,
            back = function(data)
                local sim = o.make()
                local copy = Kept.pack(data) -- the simulation goes on writing into what it gets
                if o.again then o.again(sim, copy) else Kept.unpack(sim, copy) end
                return sim
            end,
            advance = o.advance,
        }, state.sim)
    end
    begin()
    --- On to state.goal, a little at a time.
    local toGoal
    toGoal = function(first)
        UIManager:unschedule(toGoal)
        if not state.goal or not first and (not window or window.closed) then return end
        local paper = require("device"):hasEinkScreen()
        local till, ok = time.now() + time.ms(paper and 250 or 30), true
        repeat
            for _i = 1, 8 do
                if not ok or state.past.k >= state.goal then break end
                ok = pcall(state.past.next, state.past, state.sim)
            end
        until not ok or state.past.k >= state.goal or time.now() >= till
        local done = not ok or state.past.k >= state.goal
        if done then state.goal = nil keepSoon() else UIManager:scheduleIn(0.01, toGoal) end
        if done or not paper or time.now() - (state.shown or 0) > time.s(2) then
            state.shown = time.now()
            window:refresh()
        end
    end
    local function forward(f)
        state.goal = nil
        local ok = pcall(f, state.sim)
        if ok and state.past then state.past:seen(state.sim) end
    end

    --- The control for time over the picture and the words; beside the parameters only over the picture.
    local function over(width, height)
        return function(rows)
            if not bar then
                local T = o.time
                bar = TimeBar:new{
                    width = width, height = height, put = function() window:refresh() end, whole = not T or T.whole, endless = not T, say = T and T.say,
                    now = function() if T then return T.now(state.sim) end return state.past.k end,
                    length = function() if T then return T.length(state.sim) end return math.max(state.past.last, state.goal or 0) end,
                    go = function(t, last)
                        if T then
                            state.sim = T.go(state.sim, t, last) or state.sim
                        else
                            local ok, sim = pcall(state.past.before, state.past, t, state.sim)
                            if not ok then return end
                            state.sim, state.goal = sim, t
                            return toGoal(true)
                        end
                        window:refresh()
                        if last then keepSoon() end
                    end,
                }
            end
            bar.width, bar.height, bar.show_parent = width, height, window
            bar.dimen.w, bar.dimen.h = width, height
            local low = rows[-1] and rows[-1].y or height
            if state.params and rows[1] then low = math.min(low, rows[1].y + rows[1].h) end
            bar.room = { x = 0, y = 0, w = width, h = low }
            bar.overlap_offset = { 0, 0 }
            return bar
        end
    end

    local function showParams(on)
        state.params = on
        window:refresh()
        keepSoon()
    end

    local function tick()
        if not state.playing or not window or window.closed then return end
        if not (bar and bar.at) and not state.goal then -- while a finger is on the time, it stands
            forward(o.advance)
            window:refresh()
        end
        if os.time() - (state.kept or 0) >= 10 then keep() end
        UIManager:scheduleIn(1 / (o.fps or 4), tick)
    end

    local function setPlaying(on)
        if o.played and on ~= state.playing then pcall(o.played, state.sim, on) end
        state.playing, state.goal = on, nil
        if on then UIManager:scheduleIn(0.05, tick) end
        if not window.closed then
            window:refresh()
            keepSoon()
        end
    end

    --- The controls, one panel for the whole life of the window: a finger can be on it while the picture is redrawn.
    local function controls(win, width, height)
        if state.panel then
            state.panel:setWidth(width, height)
        else
            state.panel = require("apps/kos/ui/controls").new{
                width = width, height = height, specs = o.params, state = o.values, show_parent = win,
                changed = function(key)
                    local ok, new_sim, other = pcall(o.changed, state.sim, key)
                    if ok and new_sim then state.sim = new_sim end
                    if ok and other then UIManager:nextTick(function() -- not while the finger is still on the old ones
                        state.panel = nil
                        if not window.closed then window:refresh() end
                    end) end
                    begin()
                    keepSoon()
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
            { text = _("Step"), means = "step", callback = function()
                forward(o.step or o.advance)
                win:refresh()
                keepSoon()
            end },
            { text = _("Reset"), means = "reset", callback = function()
                if o.played then setPlaying(false) end
                state.sim = o.make()
                begin()
                win:refresh()
                keepSoon()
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
        if width >= Quantum.scale(700) then -- one row is enough
            for _i, b in ipairs(table.remove(rows)) do table.insert(rows[1], b) end
        end
        if o.actions then
            local more, each = {}, #rows == 1 and #o.actions or #o.actions > 3 and 2 or 3 -- so many fit side by side with their words whole
            for i, a in ipairs(o.actions) do
                local k = math.floor((i - 1) / each) + 1
                more[k] = more[k] or {}
                more[k][(i - 1) % each + 1] = { text = a.text, means = a.means == nil or a.means, callback = function()
                    a.callback(state.sim, function(sim) if sim ~= state.sim then state.sim = sim begin() end window:refresh() keepSoon() end, function() setPlaying(false) end)
                end }
            end
            for _i, row in ipairs(more) do table.insert(rows, row) end
        end
        local buttons = ButtonTable:new{ buttons = rows, width = width, show_parent = win }
        height = math.max(height, buttons:getSize().h + Quantum.rows(2)) -- a very low window scrolls: nothing lies on its bar, no button is lost
        local face = Font:getFace("infont", 15)
        local left, wide = TimeBar.beside(width) -- the control for time has a strip of its own
        local function beside(part)
            if left == 0 then return part end
            return require("ui/widget/horizontalgroup"):new{ require("ui/widget/horizontalspan"):new{ width = left }, part }
        end
        local function line(text) -- a long one goes on below instead of being cut
            local t = TextWidget:new{ text = text, face = face, max_width = wide }
            if t:isTruncated() then
                t:free()
                t = require("ui/widget/textboxwidget"):new{ text = text, face = face, width = wide }
            end
            return beside(t)
        end
        local y = { [-1] = buttons }
        local ok, scene = pcall(o.scene, state.sim)
        y[1] = ok and scene and { rest = state.params and 0.3 or 0.4, function(_w, h)
            state.picture = SceneWidget:new{ scene = scene, touch = o.touch and finger, dimen = Geom:new{ w = wide, h = h } }
            return beside(state.picture)
        end } or line(tostring(scene))
        if state.params then -- the picture gets what the controls leave, at least 0.3
            local below = buttons:getSize().h + Quantum.scale(14)
            y[2] = controls(win, width, math.floor(height * 0.7) - below)
            if y[2]:tooLow() then -- a low window: the controls get the place of the picture
                y[1], y[2], state.picture = controls(win, width, height - below), nil, nil
            end
            return { y = y, height = height, over = y[2] and over(width, height) or nil }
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
        return { y = y, height = height, gap = Quantum.scale(4), over = over(width, height) }
    end

    window = AppWindow:open{
        title = o.title,
        build = build,
        on_close = function()
            keep()
            state.left = true -- what stops now, stops only because the window closes
            if state.playing then setPlaying(false) end
        end,
    }
    window.onFlushSettings = function() if not window.closed then keep() end end -- UniOS ends or the device sleeps
    -- a picture goes on by itself; sound doesn't start without being asked for
    if record and record.playing and not o.played then setPlaying(true) end
    return window
end

return SimWindow
