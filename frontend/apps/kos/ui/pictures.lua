-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
How many pictures a second a simulation shows (functions/pictureRate.function).

masih, 2026-12-31: always the refresh rate of the screen, "unless proven otherwise"; never under 24, the least that an eye takes for a smooth
movement; nothing in between as a default, only when the user sets it.

    Pictures.hz()                       what the screen can show: Android's display, SDL's, else 60
    Pictures.chosen(), Pictures.choose(n)   the user's own number for all simulations (kos_pictures); nil: the rule above
    Pictures.rate(work, hz, now)        pure: the screen's rate or 24, from the seconds that one picture takes; now = the rate until now
    Pictures.mean(mean, value)          pure: the work of the last half second or so; it begins with 0, so slowness must be proven
    Pictures.due(open, seconds, frames, most, whole)   pure: how many frames are to be computed, and what is left of the next one

The power of the UI (masih, 2026-12-31, 12:54: "the power I give to the UI is a setting of the UI"): how much of the time the system may count and
paint while a finger moves things, in percent (kos_ui_power). After a frame it pauses so long that the rest stays free:

    Pictures.power(new)                 1 … 100; 100, the default, = as often as the screen and the phone can
    Pictures.pause(work, hz, power)     pure with all three: seconds from the end of a frame that took `work` seconds to the next one

One clock does all of it for whoever draws picture after picture:

    local clock = Pictures.clock{
        frames = 24,           -- optional: stored frames, so many a second. Without it a frame is as long as a picture of the screen
        between = true,        -- optional: what lies between two of them can be shown too, so the pictures come at the screen's rate
        paper = 4,             -- optional: pictures (and frames) a second on e-ink, 4 when it isn't said
    }
    local n, part = clock:next()     -- n frames are due now; part 0 … 1 of the one after them (only with `between`)
    …compute…    clock:computed(n)
    …paint, and in a task after it…  UIManager:scheduleIn(clock:painted(), again)
    clock.dt                         -- seconds of one frame, the same as long as the clock lives
    clock:stand()                    -- it stood still: the time until now doesn't count
]]

local time = require("ui/time")

local Pictures = { LEAST = 24 }

local KEY = "kos_pictures"

function Pictures.rate(work, hz, now)
    if hz <= Pictures.LEAST then return hz end
    if now == Pictures.LEAST then return work < 0.85 / hz and hz or now end -- back with some room to spare, so that it doesn't swing
    return work > 1 / hz and Pictures.LEAST or hz
end

function Pictures.power(new)
    if new then G_reader_settings:saveSetting("kos_ui_power", new < 100 and math.max(1, math.floor(new + 0.5)) or nil) end
    return math.max(1, math.min(100, tonumber(G_reader_settings:readSetting("kos_ui_power")) or 100))
end

function Pictures.pause(work, hz, power)
    return math.max(1 / (hz or Pictures.hz()), work * 100 / (power or Pictures.power())) - work
end

function Pictures.mean(mean, value) return mean + (value - mean) / 30 end

---------------------------------------------------------------- the clock

local Clock = {}
Clock.__index = Clock

function Pictures.clock(o)
    local paper = require("device"):hasEinkScreen()
    local c = setmetatable({ hz = Pictures.hz(), own = o.frames, between = o.between and not paper, paper = paper and (o.frames or o.paper or 4) or nil }, Clock)
    c.frames = c.own or c.paper or c.hz
    c.dt = 1 / c.frames
    c:stand()
    c.each, c.paint = 0, 0 -- the work of one frame and of one picture without its frames
    c.now = c.hz
    return c
end

function Clock:stand() self.at, self.open = nil, 0 end

--- Pictures a second.
function Clock:rate()
    local own = Pictures.chosen()
    if own then return own end
    if self.paper then return self.paper end
    if self.own and not self.between then return self.own end
    self.now = Pictures.rate(self.each * self.frames / self.hz + self.paint, self.hz, self.now)
    return self.now
end

function Clock:next()
    local now, rate = time.now(), self:rate()
    self.start, self.wait = now, 1 / rate
    local gone = self.at and time.to_s(now - self.at) or self.wait
    self.at = now
    local n
    n, self.open = Pictures.due(self.open, gone, self.frames, 2 * self.frames / rate, self.between)
    return n, self.between and math.max(0, math.min(self.open, 0.999)) or 0
end

function Clock:computed(n)
    self.computing = time.to_s(time.now() - self.start)
    if n > 0 then self.each = Pictures.mean(self.each, self.computing / n) end
end

--- Seconds until the next picture; never none, or no finger would be heard.
function Clock:painted()
    local work = time.to_s(time.now() - self.start)
    self.paint = Pictures.mean(self.paint, work - (self.computing or 0))
    return math.max(0.001, self.wait - work)
end

---------------------------------------------------------------- how many frames

--- `frames` a second are to be computed, `seconds` went by since the last picture. A device that is too slow leaves time out instead of falling
-- behind: at most `most` frames at once. A timer is never exact: the nearest number is taken, or with `whole` only what is really over.
function Pictures.due(open, seconds, frames, most, whole)
    open = open + math.min(seconds * frames, most)
    local n = math.max(0, math.floor(open + (whole and 1e-6 or 0.5)))
    return n, open - n
end

local function android(app)
    local activity = app.app.activity
    return app.jni:context(activity.vm, function(jni)
        local env, e = jni.env, jni.env[0]
        if e.PushLocalFrame(env, 16) ~= 0 then e.ExceptionClear(env) return nil end
        local function call(kind, object, name, signature)
            if object == nil then return nil end
            local answer = e[kind](env, object, e.GetMethodID(env, e.GetObjectClass(env, object), name, signature))
            if e.ExceptionCheck(env) ~= 0 then e.ExceptionClear(env) return nil end
            return answer
        end
        local manager = call("CallObjectMethod", activity.clazz, "getWindowManager", "()Landroid/view/WindowManager;")
        local display = call("CallObjectMethod", manager, "getDefaultDisplay", "()Landroid/view/Display;")
        local hz = call("CallFloatMethod", display, "getRefreshRate", "()F")
        e.PopLocalFrame(env, nil)
        return tonumber(hz)
    end)
end

local function sdl()
    local SDL = require("ffi/util").loadSDL3()
    local mode = SDL.SDL_GetCurrentDisplayMode(SDL.SDL_GetPrimaryDisplay())
    return mode ~= nil and tonumber(mode.refresh_rate) or nil
end

--- Asked anew each time: phones change it, to save energy or by a setting.
function Pictures.hz()
    if Pictures._hz then return Pictures._hz end -- a test
    local ok, app = pcall(require, "android")
    local done, hz
    if ok and type(app) == "table" and app.app and app.jni then done, hz = pcall(android, app) else done, hz = pcall(sdl) end
    hz = done and type(hz) == "number" and math.floor(hz + 0.5) or 0
    return hz >= 1 and hz or 60
end

function Pictures.chosen() return tonumber(G_reader_settings:readSetting(KEY)) end

function Pictures.choose(n)
    if n then G_reader_settings:saveSetting(KEY, n) else G_reader_settings:delSetting(KEY) end
end

return Pictures
