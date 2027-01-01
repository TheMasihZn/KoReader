-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What is not on the visible screen is not updated (functions/onlyVisible.function).

masih, 2027-01-01: "If something isn't in our render distance, so isn't in the visible screen, it must not be updated, as a law."

    Seen.now(window)            does anybody see a part of it now? Not when it was put away, lies wholly under something, is in a corridor or on a
                                sheet of the endless table that nobody sees, or when Android shows another program or a dark screen
    Seen.screen(s)              the same for a whole screen in a window (apps/kos/corridor.lua, corridorown.lua)
    Seen.wait(window, fn)       fn() once, as soon as it is seen again. Until then nothing is asked and nothing runs: whoever paints picture after
                                picture calls it instead of waiting for the next one. The same fn again: still once. A closed window is forgotten
    Seen.forget(fn)
    Seen.each(seconds, window, fn)   a function that calls fn every so many seconds while the window is seen; fn returns false: no more
    Seen.leave(yes)             nobody looks at UniOS at all (the device), or at this inner UniOS (corridorinner.lua)
    Seen.check()                UIManager: something was painted, so what was covered may be seen now

Only pictures stand still. Sound, downloads and work that somebody started go on.
]]

local Seen = {}

local waiting = {} -- fn -> { test, screen it waits in }
local away = false

local function UI() return require("ui/uimanager") end
local function Host() return package.loaded["apps/kos/hostscreen"] end
local function current() local h = Host() return h and h.current or nil end
local function inside(s, fn, ...)
    if s then return s:run(fn, ...) end
    local h = Host()
    if h then return h.outside(fn, ...) end
    return fn(...)
end

local function windowOf(w) return w and (w.moved_to or w) end

--- Only on the screen that something runs in now.
local function here(window)
    local base = window.workspace or window
    if window.closed or window._minimized or base ~= window and not base:isVisible(window) then return false end
    local stack = UI()._window_stack
    local at
    for i = #stack, 1, -1 do if stack[i].widget == base then at = i break end end
    if not at then return true end -- it is shown by somebody else, such as another system
    for i = at + 1, #stack do if stack[i].widget.covers_fullscreen then return false end end
    return not require("apps/kos/ui/own").covered(window)
end

function Seen.screen(s)
    if away or s.ended then return false end
    local window = windowOf(s.window)
    if not window then return true end -- of another system, or of nobody here
    return inside(s.parent, function()
        return Seen.now(window) and not (s.view and s.view.seen and not s.view:seen())
    end)
end

function Seen.now(window)
    if away then return false end
    window = windowOf(window)
    if not here(window) then return false end
    local s = current()
    return not (s and s.corridor) or Seen.screen(s)
end

function Seen.waitFor(test, fn) waiting[fn] = { test = test, screen = current() } end

function Seen.wait(window, fn)
    Seen.waitFor(function()
        local w = windowOf(window)
        if w.closed or w.list_closed then waiting[fn] = nil return false end
        return Seen.now(w)
    end, fn)
end

function Seen.forget(fn) waiting[fn] = nil end

function Seen.each(seconds, window, fn)
    local function again()
        local w = windowOf(window)
        if w.closed or w.list_closed then return end
        if not Seen.now(w) then return Seen.wait(w, again) end
        if fn() ~= false then UI():scheduleIn(seconds, again) end
    end
    return again
end

function Seen.check()
    if not next(waiting) then return end
    local s = current()
    if s and s.corridor then return end -- the picture of the screen it is in comes after it
    local ready
    for fn, o in pairs(waiting) do
        local of = o.screen
        if of and of.ended then waiting[fn] = nil
        elseif not s or of == s then
            if inside(of, o.test) then ready = ready or {} ready[fn] = of or false end
        end
    end
    for fn, of in pairs(ready or {}) do
        waiting[fn] = nil
        inside(of or nil, function() UI():nextTick(fn) end)
    end
end

function Seen.leave(yes)
    yes = yes and true or false
    if away == yes then return end
    away = yes
    if not away then Seen.check() end
end

return Seen
