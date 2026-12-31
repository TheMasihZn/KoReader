-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The same work in every version. CPU time of the process (user + system), not the clock.
local ffi = require("ffi")
pcall(ffi.cdef, "struct bts { long s; long n; }; int clock_gettime(int, struct bts *);")
local ts = ffi.new("struct bts")
local function cpu() ffi.C.clock_gettime(2, ffi.cast("void *", ts)) return tonumber(ts.s) * 1000 + tonumber(ts.n) / 1e6 end
local function mem(k) for l in io.lines("/proc/self/status") do local v = l:match("^" .. k .. ":%s+(%d+)") if v then return tonumber(v) / 1024 end end end
local U, Event, Dev = require("ui/uimanager"), require("ui/event"), require("device")
local Screen = Dev.screen
-- a computer searches all folders for Android's module at each question; on a phone it is there
package.preload.android = package.preload.android or function() error("module 'android' not found") end
local function out(...) io.stderr:write("BENCH ", table.concat({ ... }, " "), "\n") end
require("document/credocument").getEPubCFIFromXPointer = function() end
local function has(m) local ok, r = pcall(require, m) return ok and r or nil end
if not os.getenv("SDL") then -- the window of the computer is not UniOS's work and is not there on a phone
    local function strip(f, seen)
        if seen[f] then return end seen[f] = true
        for i = 1, 60 do local n, v = debug.getupvalue(f, i) if not n then break end
            if type(v) == "function" then
                if debug.getinfo(v, "S").source:find("framebuffer_SDL3", 1, true) and n == "render" then debug.setupvalue(f, i, function() end) out("no window work, under", debug.getinfo(f, "S").short_src)
                else strip(v, seen) end end end end
    if rawget(Screen, "_render") then strip(Screen._render, {}) else Screen._render = function() end out("no window work") end
end
local count = { paints = 0, same = 0, frames = 0, timers = 0 }
if os.getenv("SAME") then -- does a painted frame differ from the one before? In a run of its own: looking costs time
    local last, r = nil, U._repaint
    ffi.cdef"int memcmp(const void *, const void *, size_t);"
    U._repaint = function(self, ...)
        local dirty = next(self._dirty) ~= nil
        r(self, ...)
        if not dirty then return end
        count.frames = count.frames + 1
        local bb = Screen.bb local size = tonumber(bb.stride) * bb.h
        if last and last.n == size and ffi.C.memcmp(last.p, ffi.cast("void *", bb.data), size) == 0 then count.same = count.same + 1
        else last = last and last.n == size and last or { n = size, p = ffi.new("uint8_t[?]", size) } ffi.copy(last.p, ffi.cast("void *", bb.data), size) end
    end
end
local sched = U.scheduleIn
local who = {}
if os.getenv("TIMERS") then U.scheduleIn = function(self, s, f, ...)
    local i = debug.getinfo(f, "S") local k = i.short_src:match("[^/]*/?[^/]*$") .. ":" .. i.linedefined
    local g = who[k] or { n = 0, ms = 0 } who[k] = g g.n = g.n + 1
    return sched(self, s, f, ...) end end
local Prof = os.getenv("PROF") and dofile(os.getenv("BENCH_DIR") .. "/prof.lua")
local function measure(name, times, f)
    collectgarbage() collectgarbage()
    count.frames, count.same = 0, 0
    if Prof then Prof.start() end
    local all = {}
    for i = 1, times do local t = cpu() local ok, e = pcall(f, i) all[i] = cpu() - t if not ok then return out(name, "ERROR", tostring(e):sub(1, 200)) end end
    table.sort(all)
    out(name, ("%.3f"):format(all[math.ceil(times / 2)]), "frames", count.frames, "same", count.same)
    if Prof then Prof.stop(name, times) end
end
local function paint() U:setDirty("all", "ui") U:forceRePaint() end
local function top() for i = #U._window_stack, 1, -1 do local w = U._window_stack[i].widget if not w.toast then return w end end end
local steps = {}
local function add(wait, f) steps[#steps + 1] = { wait, f } end
local t0
out("start_cpu", ("%.1f"):format(START_CPU or -1), "rss", ("%.1f"):format(mem("VmRSS")))
add(0, function() t0 = cpu() end)
add(tonumber(os.getenv("IDLE") or 20), function() out("idle_ms_per_s", ("%.4f"):format((cpu() - t0) / tonumber(os.getenv("IDLE") or 20))) end)
add(0.5, function() measure("files_frame", 30, paint) end)
add(0.5, function() if has("apps/kos/windesktop") then U:broadcastEvent(Event:new("ShowAppLauncher")) end end)
add(2, function() if has("apps/kos/windesktop") then out("top", tostring(top().name)) measure("home_frame", 30, paint) end end)
add(0.5, function() for k in pairs(who) do who[k] = nil end count.frames, count.same = 0, 0 t0 = cpu() end)
local REST = os.getenv("QUICK") and 1 or tonumber(os.getenv("REST_S") or 10)
add(REST, function() out("home_idle_ms_per_s", ("%.4f"):format((cpu() - t0) / REST)) for k, g in pairs(who) do out("timer", k, g.n) end out("rest_frames", count.frames, "same", count.same) end)
-- a program opens in a later turn of the loop: wait for it, count its window, close it, wait again
local pt, opened, left
for i = 1, os.getenv("QUICK") and 0 or 6 do
    add(0.3, function() if not has("apps/kos/windows") then return end if i == 3 then collectgarbage() collectgarbage() if Prof then Prof.start() end count.frames, count.same = 0, 0 pt, opened = cpu(), 0 end -- the first two load the programs
        U:broadcastEvent(Event:new("KosOpenApp", i % 2 == 0 and "settings" or "pendulums")) end)
    add(1, function() if not has("apps/kos/windows") then return end local W = require("apps/kos/windows") if opened then opened = opened + #W.list end
        for j = #W.list, 1, -1 do local w = W.list[j] if w.close then w:close() else U:close(w) end end end)
end
add(0.7, function() if not pt then return end left = #require("apps/kos/windows").list out("program_open_close", ("%.3f"):format((cpu() - pt) / 4), "opened", opened, "left", left, "movement frames", (has("apps/kos/ui/motion") or { stats = { frames = 0 } }).stats.frames, "frames", count.frames, "same", count.same) if Prof then Prof.stop("program") end end)
add(1, function()
    local d = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
    U:show(d) d:onShowKeyboard() U:forceRePaint()
    local text = "the quick brown fox jumps over it "
    measure("typed_letter", 60, function(i) local n = (i - 1) % #text + 1 d._input_widget:addChars(text:sub(n, n)) U:forceRePaint() end)
    U:close(d) U:forceRePaint()
    measure("keyboard_open", 5, function() local e = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
        U:show(e) e:onShowKeyboard() U:forceRePaint() U:close(e) U:forceRePaint() end)
end)
add(1, function() require("apps/reader/readerui"):showReader(os.getenv("BOOK")) end)
add(5, function()
    local R = require("apps/reader/readerui").instance
    if os.getenv("SHOT") then for _, w in ipairs(U._window_stack) do out("window", tostring(w.widget.name or w.widget.title or w.widget.text or w.widget.id), w.widget.covers_fullscreen and "covers" or "") end Screen:shot(os.getenv("SHOT")) end
    if os.getenv("PAIR") then local pair = dofile(os.getenv("BENCH_DIR") .. "/pair.lua"){ U = U, Screen = Screen, cpu = cpu, out = out, Event = Event }
        pair("page_turn", 12, function(i) R:handleEvent(Event:new("GotoViewRel", i % 80 < 40 and 1 or -1)) U:forceRePaint() end)
        local d = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
        U:show(d) d:onShowKeyboard() U:forceRePaint()
        pair("typed_letter", 12, function(i) if i % 30 == 0 then d._input_widget:setText("") end d._input_widget:addChars("n") U:forceRePaint() end)
        U:close(d) U:forceRePaint() end
    measure("page_turn", 60, function(i) R:handleEvent(Event:new("GotoViewRel", i <= 40 and 1 or -1)) U:forceRePaint() end)
end)
add(1, function() out("windows_at_end", #U._window_stack) out("rss_end", ("%.1f"):format(mem("VmRSS")), "peak", ("%.1f"):format(mem("VmHWM"))) U:quit(0) end)
local function go(i) if not steps[i] then return end sched(U, steps[i][1], function() local ok, e = xpcall(steps[i][2], debug.traceback) if not ok then out("STEP", i, e) end go(i + 1) end) end
go(1)
