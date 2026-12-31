-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Simulation window: a picture drawn from a LaTeX-art scene, the formulas of the current frame
underneath, and Play / Step / Reset / Parameters / LaTeX buttons.

    SimWindow.open{
        title = "Pendulums",
        make = function() return sim end,              -- a fresh simulation (also on Reset)
        advance = function(sim, dt) end,               -- one frame, dt seconds long: always the same dt while the window lives. false: nothing moved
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
        fps = 24,                                      -- only for stored frames: so many a second. Without it a frame is a picture of the screen
        between = function(sim, part) end,             -- optional, with fps: the picture between this frame and the next, part 0 … 1. It is called
                                                       -- after `advance`, at the screen's rate, not on Pause, Step and the control for time
        paper = 4,                                     -- optional: pictures a second on e-ink, where a frame is 1 / paper seconds long
        time = {                                       -- optional: a time of its own, for the control for time (apps/kos/ui/timebar.lua)
            now = function(sim) return t end, length = function(sim) return seconds end,
            go = function(sim, t, last) return sim or nil end, -- nil: the same one; last: the finger has left
            say = function(t, length) return text end, whole = true },
        export = function(sim) return tex source end,  -- optional: LaTeX source of this frame
        zoom = function(sim) return scale end,         -- optional: the zoom of the picture (1 = natural size)
        step = function(sim, frame) end,               -- optional: what "Step" does, when it is not one frame; frame() computes one
        touch = function(sim, what, x, y, x0, y0) end, -- optional: a finger on the picture: "tap", "move" or "up"; pixels from its corner, where it is and
                                                       -- where it came down. true: the picture is drawn again
        played = function(sim, on) end,                -- optional: Play or Pause was pressed, or the window closed (on = false)
        actions = { { text =, means = "open", callback = function(sim, set, stop) end } }, -- optional: more buttons; means: apps/kos/iconmeanings.lua; set(new_sim) shows another one
    }

The control for time lies on the page at the right: up is before, down is after. Without `time` it counts the frames since the start,
and a frame that was seen can be seen again: SimWindow keeps the states (TimeBar.History). It has no last frame: a frame nobody saw yet is computed
from the last one, a little at a time, so that the page never stands still; Step, Play or Pause, Reset and another touch end that.

Pictures come at the refresh rate of the screen, or 24 a second when the device can't keep up (apps/kos/ui/pictures.lua); the time in the
simulation goes on just as fast either way. The user can set another number under Parameters, for all simulations. For each picture only what
changed is painted: the picture, the lines whose words are others, and the control for time. A window that nobody sees computes nothing.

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

local SCREENS = _("as the screen") -- the first choice, so the default
local PICTURES = { key = "kos_pictures", name = _("Pictures per second"), options = { SCREENS, 48, 30, 24, 12, 4, 1 } }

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
    self.at = bb:getWidth() == Screen.bb:getWidth() and bb:getHeight() == Screen.bb:getHeight() and { x, y } or nil
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)
    if self.scene.paint then return self.scene.paint(bb, x, y, self.dimen.w, self.dimen.h) end
    -- the letters shrink with a low picture, so that they do not lie on the curves
    local size = math.max(11, math.min(22, math.floor(self.dimen.h / Screen:scaleBySize(100) * 8)))
    local face = Font:getFace("smallinfofont", size)
    LatexArt.paint(self.scene, bb, x, y, self.dimen.w, self.dimen.h, Blitbuffer, function(b, tx, ty, text)
        local tw = TextWidget:new{ text = text, face = face }
        local s, d = tw:getSize(), self.dimen -- inside the picture: only that is painted anew
        tw:paintTo(b, math.floor(math.max(x, math.min(x + d.w - s.w, tx - s.w / 2))), math.floor(math.max(y, math.min(y + d.h - s.h, ty - s.h / 2))))
        tw:free()
    end)
end

--- A line of words that can be replaced where it stands. It knows where it was painted last on the page itself.
local Line = require("ui/widget/container/widgetcontainer"):extend{}
function Line:getSize() return self[1]:getSize() end
function Line:paintTo(bb, x, y)
    self.at = bb:getWidth() == Screen.bb:getWidth() and bb:getHeight() == Screen.bb:getHeight() and { x, y } or nil
    self[1]:paintTo(bb, x, y)
end

--- Can anybody see the window, and may a part of it (Geom) be painted alone, because nothing lies on it?
local function seen(window, part)
    local stack, base = UIManager._window_stack, window.workspace or window
    local free, here = true, false
    for i = 1, #stack do here = here or stack[i].widget == base end
    if not here then return true end -- it is shown by somebody else, such as another system
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if w == base then
            local room = window.rect and Geom:new{ x = stack[i].x + window.rect.x, y = stack[i].y + window.rect.y, w = window.rect.w, h = window.rect.h }
                or Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
            if base == window then return true, free and part and room:contains(part) end
            if not base:isVisible(window) then return false end
            local above = false
            for _i, pane in ipairs(base) do
                if above and part and part:intersectWith(Geom:new{ x = stack[i].x + pane.rect.x, y = stack[i].y + pane.rect.y, w = pane.rect.w, h = pane.rect.h }) then free = false end
                above = above or pane == window
            end
            if base.move or window.place == "float" and base.maximized ~= window and (window.opacity or 1) < 1 then free = false end
            return true, free and part and room:contains(part)
        end
        if w.covers_fullscreen then return false end
        if not w.invisible and part and (not w.dimen or part:intersectWith(w.dimen)) then free = false end
    end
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

    local clock = require("apps/kos/ui/pictures").clock{ frames = o.fps, between = o.between ~= nil, paper = o.paper }
    local function frame(sim) return o.advance(sim, clock.dt) end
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
            advance = frame,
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
        local ok, moved = pcall(f, state.sim)
        if not ok then logger.warn("SimWindow:", o.title, moved) end
        if ok and moved ~= false and state.past then state.past:seen(state.sim) end
        return ok and moved ~= false
    end

    --- The control for time over the picture and the words; beside the parameters only over the picture.
    local function over(width, height)
        return function(rows)
            state.rows = rows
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

    --- The lines under the picture: which line of the page says what.
    local function words()
        local list = {}
        if o.zoom then
            local okz, scale = pcall(o.zoom, state.sim)
            local Phase = require("apps/kos/phase")
            local decade, p = Phase.zoom(okz and scale or nil)
            if decade then list[2] = string.format("zoom 10^%d · %s  %s", decade, Phase.describe(p), Phase.ring(p, 11)) end
        end
        local okf, formulas = pcall(o.formulas, state.sim)
        for i, tex in ipairs(okf and formulas or {}) do list[2 + i] = LatexArt.unicode(tex) end
        return list
    end

    --- Only what the new frame changes, at once. false: more has changed than that, or something lies on it.
    local function paint()
        local picture, now = state.picture, state.rows
        if not picture or not picture.at or not now or not now[1] or now[1].widget ~= state.first then return false end
        local ok, scene = pcall(o.scene, state.sim)
        if not ok or not scene then return false end
        local x, y = picture.at[1], picture.at[2]
        local all = Geom:new{ x = x, y = y, w = picture.dimen.w, h = picture.dimen.h }
        local others = {}
        if not state.params then
            local texts = words()
            for i in pairs(texts) do if not state.lines[i] then return false end end
            for i, line in pairs(state.lines) do
                local text = texts[i]
                if not text then return false end
                if text ~= line.text then
                    local new, old = state.line(text), line[1]
                    local a, b = old:getSize(), new:getSize()
                    if a.h ~= b.h then new:free() return false end
                    line.text, line[1] = text, new
                    old:free()
                    if now[i] and now[i].widget == line.row then -- not on another page
                        if not line.at then return false end
                        others[#others + 1] = { line, Geom:new{ x = line.at[1], y = line.at[2], w = math.max(a.w, b.w), h = a.h } }
                    end
                end
            end
        end
        local r = bar and bar:rectNow()
        local strip = r and Geom:new{ x = bar.dimen.x + r.x, y = bar.dimen.y + r.y, w = r.w, h = r.h }
        if strip then all = all:combine(strip) end
        for _i, other in ipairs(others) do all = all:combine(other[2]) end
        local _visible, free = seen(window, all)
        if not free then return false end
        local bb = Screen.bb
        Screen:beforePaint()
        picture.scene = scene
        picture:paintTo(bb, x, y)
        for _i, other in ipairs(others) do
            local g = other[2]
            bb:paintRect(g.x, g.y, g.w, g.h, Blitbuffer.COLOR_WHITE)
            other[1]:paintTo(bb, g.x, g.y)
        end
        if strip then
            bb:paintRect(strip.x, strip.y, strip.w, strip.h, Blitbuffer.COLOR_WHITE)
            bar:paintTo(bb, bar.dimen.x, bar.dimen.y)
        end
        if require("device"):hasEinkScreen() then UIManager:setDirty(nil, "ui", all)
        else require("apps/kos/ui/sky").only(Screen, all.x, all.y, all.w, all.h) end
        return true
    end

    local tick
    local function painted() UIManager:scheduleIn(clock:painted(), tick) end
    tick = function()
        if not state.playing or not window or window.closed then return end
        if os.time() - (state.kept or 0) >= 10 then keep() end
        local visible = seen(window)
        if not visible or bar and bar.at or state.goal then -- nobody sees it, or a finger is on the time: it stands
            if not visible and o.played then forward(frame) end -- what sounds goes on
            clock:stand()
            return UIManager:scheduleIn(visible and 0.1 or 0.5, tick)
        end
        local n, part = clock:next()
        local moved = false
        for _i = 1, n do moved = forward(frame) or moved end
        if o.between and part > 0 then
            local ok, other = pcall(o.between, state.sim, part)
            moved = moved or ok and other ~= false
        end
        clock:computed(n)
        if moved and not paint() then window:refresh() end
        UIManager:scheduleIn(0, painted) -- after the painting
    end

    local function setPlaying(on)
        if o.played and on ~= state.playing then pcall(o.played, state.sim, on) end
        state.playing, state.goal = on, nil
        UIManager:unschedule(tick)
        UIManager:unschedule(painted)
        clock:stand()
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
            local specs, Pictures = { unpack(o.params) }, require("apps/kos/ui/pictures")
            specs[#specs + 1] = PICTURES
            o.values[PICTURES.key] = Pictures.chosen() or SCREENS
            state.panel = require("apps/kos/ui/controls").new{
                width = width, height = height, specs = specs, state = o.values, show_parent = win,
                changed = function(key)
                    if key == PICTURES.key then return Pictures.choose(tonumber(o.values[key])) end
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
                if o.step then
                    local single = false
                    local function one() single = true return forward(frame) end
                    local f = function(sim) return o.step(sim, one) end
                    if o.time then forward(f) else pcall(f, state.sim) if not single then forward(frame) end end
                else
                    forward(frame)
                end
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
            return t
        end
        state.line, state.lines, state.picture, state.rows = line, {}, nil, nil
        local y = { [-1] = buttons }
        local ok, scene = pcall(o.scene, state.sim)
        y[1] = ok and scene and { rest = state.params and 0.3 or 0.4, function(_w, h)
            state.picture = SceneWidget:new{ scene = scene, touch = o.touch and finger, dimen = Geom:new{ w = wide, h = h } }
            state.first = beside(state.picture)
            return state.first
        end } or beside(line(tostring(scene)))
        if state.params then -- the picture gets what the controls leave, at least 0.3
            local below = buttons:getSize().h + Quantum.scale(14)
            y[2] = controls(win, width, math.floor(height * 0.7) - below)
            if y[2]:tooLow() then -- a low window: the controls get the place of the picture
                y[1], y[2], state.picture = controls(win, width, height - below), nil, nil
            end
            return { y = y, height = height, over = y[2] and over(width, height) or nil }
        end
        for i, text in pairs(words()) do
            local l = Line:new{ text = text, line(text) }
            l.row = beside(l)
            y[i], state.lines[i] = l.row, l
        end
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
