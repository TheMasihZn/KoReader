-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Android ends a program when a touch, or its own main thread, waits for it too long ("Input dispatching timed out … Waited 10000ms").
UniOS takes touches only between two pieces of its own work, so one long calculation was enough.

A second thread answers Android instead while UniOS is busy for more than a second: it takes touches, keys and the window's commands
off Android's hands and keeps them in order; UniOS gets them at its next look (functions/touchGuard.function). While UniOS waits for
the user, that thread sleeps without waking up.

The thread is a Lua state of its own (apps/kos/qcore.lua), so no new C code and no new APK is needed.
]]
local ffi = require("ffi")
local C = ffi.C

local Guard = { AFTER = 1000, LONG = 3000 } -- ms: when the thread takes over; from when on a piece of work is written down

local SHARED = [[
typedef struct { int32_t kind, action, count, code; int64_t time; int32_t id[10], tool[10]; float x[10], y[10]; } UniosTouch;
typedef struct {
    uint64_t lock[16], bell[16];
    int32_t waiting, asleep, stop, n, lost, max;
    int64_t since;
    int32_t on, x, y, w, h, drawn, expect, part, stride, px[14], pw[14];
    uint32_t *pieces, *kept;
    int32_t kept_w, kept_h;
    UniosTouch list[2048];
} UniosGuard;
int uniosLock(void *) __asm__("pthread_mutex_lock");
int uniosUnlock(void *) __asm__("pthread_mutex_unlock");
int uniosRing(void *) __asm__("pthread_cond_signal");
int uniosClock(int, int64_t *) __asm__("clock_gettime");
void *uniosKeep(size_t, size_t) __asm__("calloc");
void uniosDrop(void *) __asm__("free");
typedef struct { int32_t width, height, stride, format; uint32_t *bits; uint32_t rest[6]; } UniosWindow;
]]
-- The picture Android shows now, kept when UniOS is left: after that there is a new, empty window, and while UniOS is still busy nobody
-- else could fill it. Who asks for one pixel gets the rest of the former picture with it. In both states; S.lock is held.
local KEEP = [==[
local function keepPicture(S, lib, window)
    if window == nil then return end
    local buffer, rect = ffi.new("UniosWindow[1]"), ffi.new("int32_t[4]", 0, 0, 1, 1)
    if lib.ANativeWindow_lock(window, ffi.cast("void *", buffer), ffi.cast("void *", rect)) < 0 then return end -- each state has names of its own for these
    local b = buffer[0]
    if b.format == 1 or b.format == 2 then
        if rect[2] - rect[0] > 1 then -- nothing was shown in it yet
            for y = 0, b.height - 1 do ffi.fill(b.bits + y * b.stride, b.width * 4) end
        else
            if S.kept ~= nil and (S.kept_w ~= b.width or S.kept_h ~= b.height) then ffi.C.uniosDrop(S.kept) S.kept = nil end
            if S.kept == nil then S.kept = ffi.cast("uint32_t *", ffi.C.uniosKeep(b.width * b.height, 4)) end
            if S.kept ~= nil then
                S.kept_w, S.kept_h = b.width, b.height
                for y = 0, b.height - 1 do ffi.copy(S.kept + y * b.width, b.bits + y * b.stride, b.width * 4) end
                if S.on == 1 and S.pieces ~= nil and S.drawn == 1 then -- without the bar
                    for y = S.y, math.min(S.y + S.h, b.height) - 1 do for x = S.x, math.min(S.x + S.w, b.width) - 1 do S.kept[y * b.width + x] = S.pieces[S.px[11]] end end
                end
            end
        end
    end
    lib.ANativeWindow_unlockAndPost(window)
end
]==]
local TOUCH, KEY, COMMAND = 1, 2, 3

-- What runs in the other state. Gets the addresses as text, gives back the address of the thread's function.
local THREAD = [=[
jit.off() jit.flush()
local ffi = require("ffi")
ffi.cdef[[
]=] .. SHARED .. [=[
int uniosWait(void *, void *) __asm__("pthread_cond_wait");
int uniosSleep(unsigned) __asm__("usleep");
int32_t AInputQueue_getEvent(void *, void **);
int32_t AInputQueue_preDispatchEvent(void *, void *);
void AInputQueue_finishEvent(void *, void *, int);
int32_t AInputEvent_getType(const void *);
int32_t AMotionEvent_getAction(const void *);
int64_t AMotionEvent_getEventTime(const void *);
size_t AMotionEvent_getPointerCount(const void *);
int32_t AMotionEvent_getPointerId(const void *, size_t);
float AMotionEvent_getX(const void *, size_t);
float AMotionEvent_getY(const void *, size_t);
int32_t AMotionEvent_getToolType(const void *, size_t);
size_t AMotionEvent_getHistorySize(const void *);
int64_t AMotionEvent_getHistoricalEventTime(const void *, size_t);
float AMotionEvent_getHistoricalX(const void *, size_t, size_t);
float AMotionEvent_getHistoricalY(const void *, size_t, size_t);
int32_t AKeyEvent_getKeyCode(const void *);
int32_t AKeyEvent_getAction(const void *);
int64_t AKeyEvent_getEventTime(const void *);
int32_t AKeyEvent_getMetaState(const void *);
int32_t AKeyEvent_getRepeatCount(const void *);
int8_t android_app_read_cmd(void *);
void android_app_pre_exec_cmd(void *, int8_t);
void android_app_post_exec_cmd(void *, int8_t);
int32_t ANativeWindow_lock(void *, UniosWindow *, int32_t *);
int32_t ANativeWindow_unlockAndPost(void *);
]]
]=] .. KEEP .. [=[
local C = ffi.C
-- volume and media keys are Android's while nobody looks
local THEIRS = { [24] = 1, [25] = 1, [79] = 1, [85] = 1, [86] = 1, [87] = 1, [88] = 1, [89] = 1, [90] = 1, [91] = 1, [126] = 1, [127] = 1, [164] = 1 }
return function(text)
    local a = {}
    for v in text:gmatch("%S+") do a[#a + 1] = v end
    local function at(i, kind) -- two halves: on Android the top byte of an address may carry a mark, too much for a number
        local high, low = a[i]:match("(%d+):(%d+)")
        return ffi.cast(kind, ffi.cast("uintptr_t", ffi.cast("uint64_t", tonumber(high)) * 4294967296ULL + tonumber(low)))
    end
    local S, app, queue, mutex, ends = at(1, "UniosGuard *"), at(2, "void *"), at(3, "void **"), at(4, "void *"), at(5, "int *")
    local window = at(6, "void **")
    local lib, glue = ffi.load(a[7]), ffi.load(a[8])
    local event, t = ffi.new("void *[1]"), ffi.new("int64_t[2]")
    local function now() C.uniosClock(1, t) return tonumber(t[0]) * 1000 + tonumber(t[1]) / 1e6 end
    local function slot()
        if S.n >= S.max then S.lost = 1 return end
        S.n = S.n + 1
        return S.list[S.n - 1]
    end
    local function put(e, action, h) -- h: one of the points in between, which Android hands over together with a movement
        local r = slot()
        if not r then -- full: only where the finger is now
            r = S.list[S.max - 1]
            if action ~= 2 or r.kind ~= 1 or r.action ~= 2 then return end
        end
        r.kind, r.action, r.time = 1, action, h and lib.AMotionEvent_getHistoricalEventTime(e, h) or lib.AMotionEvent_getEventTime(e)
        r.count = math.min(10, tonumber(lib.AMotionEvent_getPointerCount(e)))
        for i = 0, r.count - 1 do
            r.id[i], r.tool[i] = lib.AMotionEvent_getPointerId(e, i), lib.AMotionEvent_getToolType(e, i)
            if h then r.x[i], r.y[i] = lib.AMotionEvent_getHistoricalX(e, i, h), lib.AMotionEvent_getHistoricalY(e, i, h)
            else r.x[i], r.y[i] = lib.AMotionEvent_getX(e, i), lib.AMotionEvent_getY(e, i) end
        end
    end
    local function touch(e)
        local action = lib.AMotionEvent_getAction(e)
        if action == 2 then for h = 0, tonumber(lib.AMotionEvent_getHistorySize(e)) - 1 do put(e, action, h) end end
        put(e, action)
    end
    local function key(e)
        local code = lib.AKeyEvent_getKeyCode(e)
        if THEIRS[code] then return 0 end
        local r = slot()
        if r then
            r.kind, r.code, r.action, r.time = 2, code, lib.AKeyEvent_getAction(e), lib.AKeyEvent_getEventTime(e)
            r.id[0], r.id[1] = lib.AKeyEvent_getMetaState(e), lib.AKeyEvent_getRepeatCount(e)
        end
        return 1
    end
    local function serve()
        while true do -- the window comes or goes, UniOS is left or opened: Android's main thread waits for these
            local c = glue.android_app_read_cmd(app)
            if c == -1 then break end
            if c == 13 or c == 2 then keepPicture(S, lib, window[0]) end -- UniOS is left, the window goes
            glue.android_app_pre_exec_cmd(app, c)
            glue.android_app_post_exec_cmd(app, c)
            local r = slot()
            if r then r.kind, r.code = 3, c end
        end
        C.uniosLock(mutex) -- Android takes the queue away only under this lock
        if queue[0] ~= nil then
            while lib.AInputQueue_getEvent(queue[0], event) >= 0 do
                if lib.AInputQueue_preDispatchEvent(queue[0], event[0]) == 0 then
                    local kind, handled = lib.AInputEvent_getType(event[0]), 1
                    if kind == 2 then touch(event[0]) elseif kind == 1 then handled = key(event[0]) end
                    lib.AInputQueue_finishEvent(queue[0], event[0], handled)
                end
            end
        end
        C.uniosUnlock(mutex)
    end
    -- The bar: how long UniOS is busy and how far it is. Only this thread can show it then. The pieces (text, digits, colours) were
    -- painted by UniOS beforehand (workbar.lua): 0 to 9 the digits, 10 the words, 11 "s", 12 "/", 13 two pixels: line, line filled.
    local buffer, rect, shown = ffi.new("UniosWindow[1]"), ffi.new("int32_t[4]"), nil
    local function bar(busy)
        if S.on == 0 or window[0] == nil then return end
        local part = S.part >= 0 and S.part / 1000 or S.expect > 0 and math.min(0.95, busy / S.expect) or 0
        local filled, seconds = math.floor(S.w * part), math.floor(busy / 1000)
        local now_shown = seconds * 10000 + filled
        if now_shown == shown and S.drawn == 1 then return end
        rect[0], rect[1], rect[2], rect[3] = S.x, S.y, S.x + S.w, S.y + S.h
        if lib.ANativeWindow_lock(window[0], buffer, rect) < 0 then return end
        local b = buffer[0]
        if (b.format == 1 or b.format == 2) and S.x + S.w <= b.width and S.y + S.h <= b.height then
            local line, back = S.pieces + S.px[13], S.pieces[S.px[11]]
            -- Android gives the former picture back only where nothing else is asked for; a new window has none
            local x0, y0, x1, y1 = S.x, S.y, S.x + S.w, S.y + S.h
            if rect[0] < x0 or rect[1] < y0 or rect[2] > x1 or rect[3] > y1 then x0, y0, x1, y1 = 0, 0, b.width, b.height end
            if y1 - y0 > S.h and S.kept ~= nil and S.kept_w == b.width and S.kept_h == b.height then
                for y = 0, b.height - 1 do ffi.copy(b.bits + y * b.stride, S.kept + y * b.width, b.width * 4) end -- as UniOS was left
                x0, y0, x1, y1 = S.x, S.y, S.x + S.w, S.y + S.h
            end
            local first = b.bits + y0 * b.stride + x0
            for x = 0, x1 - x0 - 1 do first[x] = back end
            for y = y0 + 1, y1 - 1 do ffi.copy(b.bits + y * b.stride + x0, first, (x1 - x0) * 4) end
            local x = S.x
            local function put(i)
                local w = math.min(S.pw[i], S.x + S.w - x)
                for y = 0, S.h - 1 do ffi.copy(b.bits + (S.y + y) * b.stride + x, S.pieces + y * S.stride + S.px[i], w * 4) end
                x = x + w
            end
            local function number(n) for d in ("%d"):format(n):gmatch("%d") do put(tonumber(d)) end put(11) end
            put(10) number(seconds)
            if S.expect > 0 then put(12) number(math.ceil(math.max(S.expect, busy) / 1000)) end
            for y = S.y + S.h - math.max(2, math.floor(S.h / 8)), S.y + S.h - 1 do
                local row = b.bits + y * b.stride + S.x
                for i = 0, S.w - 1 do row[i] = line[i < filled and 1 or 0] end
            end
        end
        lib.ANativeWindow_unlockAndPost(window[0])
        S.drawn, shown = 1, now_shown
    end
    local function run()
        C.uniosLock(S.lock)
        while S.stop == 0 and ends[0] == 0 do
            if S.waiting == 1 then
                S.asleep = 1
                while S.waiting == 1 and S.stop == 0 do C.uniosWait(S.bell, S.lock) end
                S.asleep = 0
            end
            C.uniosUnlock(S.lock)
            C.uniosSleep(250000)
            C.uniosLock(S.lock)
            local busy = now() - tonumber(S.since)
            if S.stop == 0 and S.waiting == 0 and busy > ]=] .. Guard.AFTER .. [=[ then serve() bar(busy) end
        end
        C.uniosUnlock(S.lock)
    end
    started = ffi.cast("void *(*)(void *)", function() pcall(run) return nil end)
    return ("%.0f"):format(tonumber(ffi.cast("uintptr_t", started))) -- tostring keeps 14 digits, an address has up to 15
end
]=]

local S, clock
local function now()
    C.uniosClock(C.CLOCK_MONOTONIC, clock)
    return tonumber(clock[0]) * 1000 + tonumber(clock[1]) / 1e6
end

-- Hands what was kept to KOReader's own reader of events (ffi/input_android.lua), as if it came from Android now: all of one kind that
-- lie one after another. It looks its functions up in android.lib and android.glue each time.
local function replay(android, wait)
    local lib, glue = android.lib, android.glue
    local at, command = Guard.at, S.list[Guard.at].kind == COMMAND
    local function rec(e) return S.list[tonumber(ffi.cast("intptr_t", e)) - 1] end
    local function more() return at < S.n and (S.list[at].kind == COMMAND) == command end
    android.lib = setmetatable({
        ALooper_pollOnce = function() return command and C.LOOPER_ID_MAIN or C.LOOPER_ID_INPUT end,
        AInputQueue_getEvent = function(_, e)
            if not more() then return -1 end
            at = at + 1
            e[0] = ffi.cast("AInputEvent *", ffi.cast("intptr_t", at))
            return 0
        end,
        AInputQueue_preDispatchEvent = function(_, e) -- a key that KeyGate would leave to Android is no key for UniOS
            local r, gate = rec(e), android._keygate
            if r.kind ~= KEY or not gate then return 0 end
            local ok, keep = pcall(gate.filter, gate, r.code, r.action, r.id[0], r.id[1])
            return ok and not keep and 1 or 0
        end,
        AInputQueue_finishEvent = function() end,
        AInputEvent_getType = function(e) return rec(e).kind == KEY and C.AINPUT_EVENT_TYPE_KEY or C.AINPUT_EVENT_TYPE_MOTION end,
        AMotionEvent_getAction = function(e) return rec(e).action end,
        AMotionEvent_getEventTime = function(e) return rec(e).time end,
        AMotionEvent_getPointerCount = function(e) return rec(e).count end,
        AMotionEvent_getPointerId = function(e, i) return rec(e).id[i] end,
        AMotionEvent_getX = function(e, i) return rec(e).x[i] end,
        AMotionEvent_getY = function(e, i) return rec(e).y[i] end,
        AMotionEvent_getToolType = function(e, i) return rec(e).tool[i] end,
        AMotionEvent_getHistorySize = function() return 0 end, -- the points in between are events of their own here
        AKeyEvent_getMetaState = function(e) return rec(e).id[0] end,
        AKeyEvent_getRepeatCount = function(e) return rec(e).id[1] end,
        AKeyEvent_getKeyCode = function(e) return rec(e).code end,
        AKeyEvent_getAction = function(e) return rec(e).action end,
        AKeyEvent_getEventTime = function(e) return rec(e).time end,
    }, { __index = function(_, k) -- a question about an event that is not known here must never reach Android: these events are not its own
        if type(k) == "string" and k:find("^A%a+Event_get") then return function() return 0 end end
        return lib[k]
    end })
    android.glue = {
        android_app_read_cmd = function()
            if not more() then return -1 end
            at = at + 1
            return S.list[at - 1].code
        end,
        android_app_pre_exec_cmd = function() end, android_app_post_exec_cmd = function() end, -- done by the thread
    }
    local ok, a, b, c = pcall(wait, 0, 0)
    android.lib, android.glue = lib, glue
    Guard.at = at
    if not ok then error(a, 0) end
    return a, b, c
end

--- Starts the thread and puts it between UniOS and Android. android: the launcher's table; input: ffi/input_android.
-- framebuffer: whose _updateWindow draws into Android's window. libs: names of Android's libraries, for the test.
-- Returns true, or nil and why; then everything stays as it was.
function Guard.install(android, input, framebuffer, libs)
    if S or not android.app then return nil, "already there, or no window" end
    local ok, why = pcall(function()
        ffi.cdef(SHARED .. [[ int uniosThread(uint64_t *, void *, void *, void *) __asm__("pthread_create"); ]])
        local QCore = require("apps/kos/qcore")
        local other = assert(QCore.inner())
        assert(other:load("return (function() " .. THREAD .. " end)()(...)", "touchguard"))
        clock = ffi.new("int64_t[2]")
        local app = android.app
        local s = ffi.cast("UniosGuard *", C.uniosKeep(1, ffi.sizeof("UniosGuard"))) -- zeros are an open lock; never given back
        assert(s ~= nil, "no memory")
        s.max, s.since, s.part = 2048, now(), -1
        local function address(p)
            local v = ffi.cast("uint64_t", ffi.cast("uintptr_t", p))
            return ("%d:%.0f"):format(tonumber(v / 4294967296ULL), tonumber(v % 4294967296ULL))
        end
        libs = libs or { "libandroid.so", "libluajit-launcher.so" }
        local fine, start = other:call(nil, table.concat({ address(s), address(app), address(ffi.cast("char *", app) + ffi.offsetof("struct android_app", "inputQueue")),
            address(ffi.cast("char *", app) + ffi.offsetof("struct android_app", "mutex")),
            address(ffi.cast("char *", app) + ffi.offsetof("struct android_app", "destroyRequested")),
            address(ffi.cast("char *", app) + ffi.offsetof("struct android_app", "window")), libs[1], libs[2] }, " "))
        assert(fine and tonumber(start), start)
        Guard.other, Guard.thread = other, ffi.new("uint64_t[1]")
        assert(C.uniosThread(Guard.thread, nil, ffi.cast("void *", ffi.cast("uintptr_t", tonumber(start))), nil) == 0, "no thread")
        S = s
    end)
    if not ok then return nil, tostring(why) end
    Guard.at = 0
    local wait = input.waitForEvent
    input.waitForEvent = function(sec, usec)
        if Guard.before then pcall(Guard.before) end
        C.uniosLock(S.lock)
        local t = now()
        local busy = t - tonumber(S.since)
        if Guard.at >= S.n then S.n, Guard.at = 0, 0 end
        local kept = S.n > 0
        if kept then S.since = t else S.waiting = 1 end
        local again
        if S.drawn == 1 then -- the bar goes, UniOS's own picture is there again
            S.drawn = 0
            again, S.since = true, now() -- else the thread would draw it once more
        end
        S.expect, S.part = 0, -1
        C.uniosUnlock(S.lock)
        if again and Guard.screen then pcall(Guard.screen._updateWindow, Guard.screen) end -- as it is now: the sky was put into it later
        if busy > Guard.LONG and Guard.on_long then pcall(Guard.on_long, busy, S.n) end
        if kept then return replay(android, wait) end
        local a, b, c = wait(sec, usec)
        C.uniosLock(S.lock)
        S.waiting, S.since = 0, now()
        if S.asleep == 1 then C.uniosRing(S.bell) end
        C.uniosUnlock(S.lock)
        return a, b, c
    end
    if framebuffer then
        local draw = framebuffer._updateWindow
        framebuffer._updateWindow = function(...) -- the window must not go while it is drawn
            C.uniosLock(S.lock)
            local good, err = pcall(draw, ...)
            C.uniosUnlock(S.lock)
            if not good then error(err, 0) end
        end
    end
    return true
end

--- How the bar looks and where: { x, y, w, h, stride, pieces = uint32_t *, px = { 14 offsets }, pw = { 14 widths } }; nil: no bar.
function Guard.bar(t)
    if not S then return end
    local copy
    if t then
        copy = ffi.cast("uint32_t *", C.uniosKeep(t.stride * t.h, 4))
        if copy == nil then return end
        ffi.copy(copy, t.pieces, t.stride * t.h * 4)
    end
    C.uniosLock(S.lock)
    local old = S.pieces
    S.on = 0
    if t then
        S.x, S.y, S.w, S.h, S.stride, S.pieces, S.on = t.x, t.y, t.w, t.h, t.stride, copy, 1
        for i = 1, 14 do S.px[i - 1], S.pw[i - 1] = t.px[i], t.pw[i] end
    end
    C.uniosUnlock(S.lock)
    if t and old ~= nil then C.uniosDrop(old) end
end

--- UniOS is left: what it shows now is kept for the moment it comes back (the thread does the same when UniOS is busy).
local keep
function Guard.keep(app, lib)
    if not S then return end
    keep = keep or loadstring("local ffi = require('ffi') " .. KEEP .. " return keepPicture")()
    C.uniosLock(S.lock)
    pcall(keep, S, lib, app.window)
    C.uniosUnlock(S.lock)
end

--- What is about to start takes about so long, in ms (0: not known). How far it is, 0 to 1, when it knows that itself.
function Guard.expect(ms) if S then S.expect = math.min(ms, 1e9) end end
function Guard.progress(part) if S then S.part = part and math.max(0, math.min(1000, part * 1000)) or -1 end end

--- UniOS ends: the thread goes too.
function Guard.stop()
    if not S then return end
    C.uniosLock(S.lock)
    S.stop = 1
    C.uniosRing(S.bell)
    C.uniosUnlock(S.lock)
end

return Guard
