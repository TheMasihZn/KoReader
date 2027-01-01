-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[ Android must be answered while UniOS computes, and no touch may get lost or change its place.
    LD_LIBRARY_PATH=<KOReader's libs> KO_RUN=<KOReader's folder> luajit tests/kos/touchguardtest.lua      needs cc ]]
package.path = "frontend/?.lua;" .. package.path
local ffi = require("ffi")
local dir = os.tmpname() os.remove(dir)
local so = dir .. ".so"
assert(os.execute("cc -shared -fPIC -o " .. so .. " tests/kos/touchguard/standin.c -lpthread") == 0, "cc")
local run = os.getenv("KO_RUN")
if run then package.path = package.path .. ";" .. run .. "/?.lua" require("ffi/posix_h") require("ffi/linux_input_h") else ffi.cdef("enum { CLOCK_MONOTONIC = 1 };") end
ffi.cdef[[
typedef struct AInputEvent AInputEvent;
struct android_app { char a[96]; void *inputQueue; uint64_t mutex[8]; int destroyRequested; void *window; };
enum { LOOPER_ID_MAIN = 1, LOOPER_ID_INPUT = 2, AINPUT_EVENT_TYPE_KEY = 1, AINPUT_EVENT_TYPE_MOTION = 2 };
void t_event(int, int, int); void t_command(int); double t_worst(void); int t_waiting(void); int t_commands(void);
int AInputQueue_getEvent(void *, AInputEvent **); int AInputEvent_getType(void *); float AMotionEvent_getX(void *, size_t); int AKeyEvent_getKeyCode(void *);
void AInputQueue_finishEvent(void *, void *, int);
int8_t android_app_read_cmd(void *); void android_app_pre_exec_cmd(void *, int8_t); void android_app_post_exec_cmd(void *, int8_t);
int usleep(unsigned); int t_posted(void); uint32_t t_pixel(int, int);
]]
ffi.cdef[[ void t_paint(uint32_t); void t_fresh(void);
typedef struct ANativeWindow ANativeWindow; typedef struct ARect { int32_t left, top, right, bottom; } ARect; // as the launcher declares them
typedef struct ANativeWindow_Buffer { int32_t width, height, stride, format; void *bits; uint32_t reserved[6]; } ANativeWindow_Buffer;
int32_t ANativeWindow_lock(ANativeWindow *, ANativeWindow_Buffer *, ARect *); int32_t ANativeWindow_unlockAndPost(ANativeWindow *); ]]
local lib = ffi.load(so)
local room = ffi.new("struct android_app[1]")
local app = ffi.cast("struct android_app *", room)
app.inputQueue = ffi.cast("void *", 1)
app.window = ffi.cast("void *", 1)
local android = { app = app, lib = setmetatable({ ALooper_pollOnce = function() return 2 end }, { __index = function(_, k) return lib[k] end }), glue = lib }
local got = {}
-- a small copy of what ffi/input_android.lua does
local input = { waitForEvent = function()
    if android.lib.ALooper_pollOnce() == 1 then
        local c = android.glue.android_app_read_cmd(app)
        while c ~= -1 do got[#got + 1] = "c" .. c c = android.glue.android_app_read_cmd(app) end
    else
        local e = ffi.new("AInputEvent *[1]")
        while android.lib.AInputQueue_getEvent(app.inputQueue, e) >= 0 do
            local kind = android.lib.AInputEvent_getType(e[0])
            got[#got + 1] = kind == 1 and "k" .. android.lib.AKeyEvent_getKeyCode(e[0]) or "t" .. tonumber(android.lib.AMotionEvent_getX(e[0], 0))
            android.lib.AInputQueue_finishEvent(app.inputQueue, e[0], 1)
        end
    end
    return true, got
end }
local function busy(s, each) local t = os.clock() local n = 0 while os.clock() - t < s do n = n + 1 if each and n % 2e6 == 0 then each() end end end
local Guard = require("device/android/touchguard")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local drew = {}
local screen = { _updateWindow = function() drew[#drew + 1] = "window" end }
assert(Guard.install(android, input, screen, { so, so }))
local inner = screen._updateWindow -- what the sky does (apps/kos/ui/sky.lua): it is put around the drawing after the guard
screen._updateWindow = function(s) drew[#drew + 1] = "sky" inner(s) end
Guard.screen = screen
input.waitForEvent(0, 0)
local long
Guard.on_long = function(ms, kept) long = { ms, kept } end
-- busy for four seconds: a touch, a key, the window goes, another touch
lib.t_event(2, 0, 0) lib.t_event(2, 1, 0) lib.t_event(1, 0, 4) lib.t_event(1, 0, 24)
local done
busy(2.5) lib.t_command(6) lib.t_event(2, 0, 0) busy(1.5, function() done = lib.t_commands() end)
check(lib.t_waiting() == 0, "nothing waits any more: " .. lib.t_waiting())
local worst = lib.t_worst()
check(worst > 0 and worst < 2000, "Android waited " .. math.floor(worst) .. " ms")
check(lib.t_commands() == 1 and done == 1, "the window's command was done meanwhile")
got = {}
for _ = 1, 4 do input.waitForEvent(0, 0) end
check(table.concat(got, " ") == "t0 t1 k4 c6 t4", "all in order: " .. table.concat(got, " "))
check(long and long[1] > 3000 and long[1] < 6000, "the long work is known: " .. tostring(long and long[1]))
-- what comes while UniOS looks goes straight on
got = {}
lib.t_event(2, 0, 0) input.waitForEvent(0, 0)
check(table.concat(got, " ") == "t5", "directly: " .. table.concat(got, " "))
-- more than it keeps: nothing waits, nothing breaks
got = {}
for _ = 1, 3000 do lib.t_event(2, 2, 0) end
busy(2.5)
check(lib.t_waiting() == 0, "a flood is taken too")
input.waitForEvent(0, 0)
check(#got == 2048 and got[2048] == "t3005", "the last place is the newest one: " .. #got .. " " .. tostring(got[2048]))
-- the bar: only while UniOS is busy, with what is known about the length, and UniOS's own picture afterwards
check(lib.t_posted() == 0, "no bar without its pieces")
local pieces, px, pw = ffi.new("uint32_t[?]", 30 * 8), {}, {}
for i = 1, 14 do px[i], pw[i] = (i - 1) * 2, 2 for y = 0, 7 do pieces[y * 30 + px[i]], pieces[y * 30 + px[i] + 1] = 100 + i, i == 14 and 999 or 100 + i end end
Guard.bar{ x = 10, y = 50, w = 100, h = 8, stride = 30, pieces = pieces, px = px, pw = pw }
input.waitForEvent(0, 0)
Guard.expect(10000)
busy(2.4)
local times = lib.t_posted()
check(times >= 2 and times <= 8, "painted when something changes, at most four times a second: " .. times)
local function at(x) return tonumber(lib.t_pixel(x, 50)) end
check(at(10) == 111 and at(12) == 103 and at(14) == 112 and at(16) == 113 and at(18) == 102 and at(20) == 101, "Working 2 s / 10 s")
check(tonumber(lib.t_pixel(20, 57)) == 999 and tonumber(lib.t_pixel(60, 57)) == 114, "about a fifth of the line is filled")
check(tonumber(lib.t_pixel(0, 0)) == 112, "a new window gets the ground")
-- left while it is busy: the picture is kept, and a new window shows it again instead of an empty ground
input.waitForEvent(0, 0) lib.t_posted()
for i, c in ipairs{ 13, 99 } do -- once by the thread, once by UniOS itself
    lib.t_paint(4000 + c)
    if c == 13 then lib.t_command(c) busy(1.6) input.waitForEvent(0, 0) else Guard.keep(app, android.lib) end
    lib.t_paint(0) lib.t_fresh()
    busy(1.6)
    check(tonumber(lib.t_pixel(0, 0)) == 4000 + c and tonumber(lib.t_pixel(199, 99)) == 4000 + c, "the picture is there again " .. i .. ": " .. tonumber(lib.t_pixel(0, 0)))
    check(at(10) == 111 and tonumber(lib.t_pixel(150, 52)) == 4000 + c, "with the bar in its place " .. i)
    input.waitForEvent(0, 0)
end
drew = {}
busy(1.2)
Guard.progress(0.5)
busy(0.5)
check(tonumber(lib.t_pixel(58, 57)) == 999 and tonumber(lib.t_pixel(62, 57)) == 114, "who knows its progress says so")
check(#drew == 0, "nobody draws the picture while the bar is there")
input.waitForEvent(0, 0) lib.t_posted()
check(table.concat(drew, " ") == "sky window", "the bar goes: the picture as it is drawn now, with the sky behind it: " .. table.concat(drew, " "))
busy(0.6)
check(lib.t_posted() == 0, "none for short work")
input.waitForEvent(0, 0)
package.loaded["ui/uimanager"] = { }
local read = require("device/android/workbar").read("2027-01-01 10:00:00\t13.0\t2\tHome\tpainting 12.5\n2027-01-01 10:01:00\t4.0\t0\tHome\tplugins/a.lua:30 3.9\n2027-01-01 10:02:00\t9.0\t2\tHome\tpainting 8.5\nold line\t4.0\t2\tHome\n")
check(read.painting == 8500 and read["plugins/a.lua:30"] == 3900, "how long it took the last time")
-- at rest the thread sleeps: no processor time while UniOS waits
local wait = android.lib.ALooper_pollOnce
rawset(android.lib, "ALooper_pollOnce", function() ffi.C.usleep(600000) local c = os.clock() ffi.C.usleep(1500000) check(os.clock() - c < 0.002, "asleep while UniOS waits: " .. os.clock() - c) return 2 end)
input.waitForEvent(0, 0)
rawset(android.lib, "ALooper_pollOnce", wait)
Guard.stop() ffi.C.usleep(400000)
if run then -- KOReader's own reader: all it asks about an event must be known here
    ffi.cdef[[
    enum { AMOTION_EVENT_ACTION_MASK = 255, AMOTION_EVENT_ACTION_POINTER_INDEX_MASK = 65280, AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT = 8,
        AMOTION_EVENT_ACTION_DOWN = 0, AMOTION_EVENT_ACTION_UP = 1, AMOTION_EVENT_ACTION_MOVE = 2, AMOTION_EVENT_ACTION_CANCEL = 3,
        AMOTION_EVENT_ACTION_POINTER_DOWN = 5, AMOTION_EVENT_ACTION_POINTER_UP = 6, ALOOPER_POLL_TIMEOUT = -3, ALOOPER_POLL_ERROR = -4,
        LOOPER_ID_USER = 3, APP_CMD_LOST_FOCUS = 7, AKEYCODE_BACK = 4, AKEYCODE_VOLUME_UP = 24, AKEYCODE_VOLUME_DOWN = 25, AKEYCODE_MEDIA_PLAY_PAUSE = 85,
        AKEYCODE_MEDIA_PLAY = 126, AKEYCODE_MEDIA_PAUSE = 127, AKEYCODE_MEDIA_STOP = 86, AKEYCODE_MEDIA_NEXT = 87, AKEYCODE_MEDIA_PREVIOUS = 88,
        AKEYCODE_MEDIA_REWIND = 89, AKEYCODE_MEDIA_FAST_FORWARD = 90, AKEYCODE_HEADSETHOOK = 79, AKEYCODE_POWER = 26, AKEYCODE_MUTE = 91,
        AKEYCODE_VOLUME_MUTE = 164, AKEY_EVENT_ACTION_DOWN = 0, AKEY_EVENT_ACTION_UP = 1 };
    struct android_poll_source;
    ]]
    package.loaded["device/android/touchguard"] = nil
    local again = { app = app, glue = lib, isTouchscreenIgnored = function() return false end, isBackButtonIgnored = function() return false end,
        getVolumeKeysIgnored = function() return false end, LOGI = print, LOGE = print,
        lib = setmetatable({ ALooper_pollOnce = function() return 2 end, AMOTION_EVENT_TOOL_TYPE_STYLUS = 2, AMOTION_EVENT_TOOL_TYPE_ERASER = 4 },
            { __index = function(_, k) return lib[k] end }) }
    package.loaded.android = again
    again._keygate = { filter = function(_, code) return code ~= 131 end }
    local reader = dofile("tests/kos/touchguard/reader.lua")
    local cdef = ffi.cdef -- the types are known from the first guard
    ffi.cdef = function(t) if not t:find("UniosGuard") then return cdef(t) end end
    local second = require("device/android/touchguard")
    assert(second.install(again, reader, nil, { so, so }))
    ffi.cdef = cdef
    reader.waitForEvent(0, 0)
    lib.t_event(2, 0, 0) lib.t_event(2, 2, 3) lib.t_event(2, 1, 0) lib.t_event(1, 0, 4) lib.t_event(1, 0, 131) lib.t_command(6)
    busy(1.8)
    check(lib.t_waiting() == 0, "the real reader: nothing waits")
    local seen = {}
    for _ = 1, 2 do
        local ok, list = reader.waitForEvent(0, 0)
        for _, e in ipairs(ok and list or {}) do
            if e.code == 53 then seen[#seen + 1] = "x" .. e.value elseif e.code == 55 then seen[#seen + 1] = "pen" .. e.value
            elseif e.code == 57 then seen[#seen + 1] = e.value < 0 and "up" or "down" elseif e.type == 1 then seen[#seen + 1] = "key" .. e.code
            elseif e.type == 4 then seen[#seen + 1] = "command" .. e.code end
        end
    end
    seen = table.concat(seen, " "):gsub("x3%d%d%d", "x")
    check(seen == "command6 pen1 down x x1000 x1001 x1002 x up x key4", "the real reader gets pen, points in between, key and command: " .. seen)
    second.stop() ffi.C.usleep(400000)
end
-- an address has up to 15 digits, Lua's own text of a number 14: on Android the thread began 2 bytes too far and UniOS crashed
local source = io.open("frontend/device/android/touchguard.lua"):read("*a")
check(not source:find("tostring%(tonumber%(ffi%.cast") and ("%.0f"):format(0x72bccf0b5018) == "126155253043224", "addresses as exact text")
os.remove(so)
print(("touchguard: %d checks, %d failed"):format(n, failed))
os.exit(failed == 0 and 0 or 1, false)
