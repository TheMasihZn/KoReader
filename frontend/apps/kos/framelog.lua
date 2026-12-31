-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[==[--
FrameLog: writes down every slow frame, so a lag on the phone can be found from its log
instead of guessed (masih, 2026-12-22: "when the keyboard opens, 7 frames a second become
seconds per frame").

A frame is one UIManager repaint: the windows that were painted (each with its own time) and
the blit to Android's window. Frames slower than SLOW_MS go to Q/logs/frames/<device>-<day>.jsonl,
one JSON line each, with whether the keyboard was open and where. Q sync brings the file to the
other devices, so it can be read on the PC. Nothing is written while frames are fast.

    {"ts":"2026-12-22T16:40:01","ms":1840,"blit_ms":35,"kbd":"docked","vp":"0,0,1812x1400",
     "windows":[["Workspace",12],["VirtualKeyboard",1790]],"stack":4}

Off with the setting kos_framelog = false. Pure part (`entry`) is tested by tools/corridor/framelog_test.lua.
]==]

local FrameLog = { SLOW_MS = 150, MAX_PER_MINUTE = 30 }

local function name(w)
    return tostring(w.name or w.id or (w.title and ("“" .. tostring(w.title) .. "”")) or "?")
end

local function esc(s)
    return (tostring(s):gsub('[%z\1-\31"\\]', function(c)
        return c == '"' and '\\"' or c == "\\" and "\\\\" or string.format("\\u%04x", c:byte())
    end))
end

--- Pure: one JSON line for a frame.
function FrameLog.entry(f)
    local ws = {}
    for _, w in ipairs(f.windows or {}) do
        ws[#ws + 1] = string.format('["%s",%d]', esc(w[1]), math.floor(w[2] + 0.5))
    end
    return string.format('{"ts":"%s","ms":%d,"blit_ms":%d,"kbd":"%s","vp":"%s","windows":[%s],"stack":%d}\n',
        esc(f.ts or ""), math.floor((f.ms or 0) + 0.5), math.floor((f.blit_ms or 0) + 0.5), esc(f.kbd or "closed"),
        esc(f.vp or ""), table.concat(ws, ","), f.stack or 0)
end

local function now_ms()
    local ok, time = pcall(require, "ui/time")
    if ok and time.now then return time.to_ms(time.now()) end
    return os.clock() * 1000
end

local function keyboardState()
    local ok, KP = pcall(require, "apps/kos/kbdplace")
    if not ok then return "?" end
    local ok2, info = pcall(KP.get)
    if not ok2 or not info or not info.visible then return "closed" end
    return tostring(info.mode or "open")
end

local function path()
    local q = require("apps/kos/qfractal").here()
    local Device = require("device")
    local dev = tostring(Device.model or "device"):gsub("[^%w%._-]+", "-")
    return q .. "/logs/frames", string.format("%s/logs/frames/%s-%s.jsonl", q, dev, os.date("%Y-%m-%d"))
end

--- Wraps UIManager's repaint and the screen's blits. Once.
function FrameLog.install(UIManager, Screen)
    if FrameLog.installed or (G_reader_settings and G_reader_settings:isFalse("kos_framelog")) then return end
    FrameLog.installed = true
    local blit = 0
    for _, m in ipairs({ "refreshFullImp", "refreshPartialImp", "refreshFlashPartialImp", "refreshUIImp",
                         "refreshFlashUIImp", "refreshFastImp" }) do
        local orig = Screen[m]
        if type(orig) == "function" then
            Screen[m] = function(self, ...)
                local t0 = now_ms()
                local r = orig(self, ...)
                blit = blit + (now_ms() - t0)
                return r
            end
        end
    end
    local written, minute = 0, 0
    local orig_repaint = UIManager._repaint
    UIManager._repaint = function(self, ...)
        local stack = self._window_stack
        local times, wrapped = {}, {}
        for _, win in ipairs(stack) do
            local w = win.widget
            local own = rawget(w, "paintTo") -- nil when it is the class's method
            local f = w.paintTo
            if type(f) == "function" then
                wrapped[#wrapped + 1] = { w, own }
                w.paintTo = function(this, ...)
                    local t0 = now_ms()
                    local r = f(this, ...)
                    times[#times + 1] = { name(this), now_ms() - t0 }
                    return r
                end
            end
        end
        blit = 0
        local t0 = now_ms()
        local ok, r = pcall(orig_repaint, self, ...)
        local ms = now_ms() - t0
        -- last first: a window that is twice in the stack gets its own method back, not our wrapper
        for i = #wrapped, 1, -1 do wrapped[i][1].paintTo = wrapped[i][2] end
        if not ok then error(r, 0) end
        if ms >= FrameLog.SLOW_MS then
            local m = math.floor(os.time() / 60)
            if m ~= minute then minute, written = m, 0 end
            if written < FrameLog.MAX_PER_MINUTE then
                written = written + 1
                local FileGate = require("apps/kos/filegate")
                pcall(FileGate.as, FileGate.SYSTEM, function() -- not of the program that asked for the picture
                    local vp = Screen.viewport
                    local dir, file = path()
                    require("util").makePath(dir)
                    local f = io.open(file, "ab")
                    if f then
                        f:write(FrameLog.entry{
                            ts = os.date("!%Y-%m-%dT%H:%M:%S"), ms = ms, blit_ms = blit, kbd = keyboardState(),
                            vp = vp and string.format("%d,%d,%dx%d", vp.x, vp.y, vp.w, vp.h) or "",
                            windows = times, stack = #stack,
                        })
                        f:close()
                    end
                end)
            end
        end
        return r
    end
end

return FrameLog
