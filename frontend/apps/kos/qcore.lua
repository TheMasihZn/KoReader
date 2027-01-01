-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The Rust kernel (kernel/qcore) from Lua, and the check that it does what qstate.lua does.
On Android the APK holds it as libqcore.so. UniOS still runs qstate.lua; `QUI kernel` compares the two.
Needs LuaJIT. The declarations are those of kernel/qcore/qcore.h (tests/kos/qcoretest.lua compares them).
]]
local QState = require("apps/kos/qstate")

local QCore = {}
QCore.__index = QCore

QCore.CDEF = [[
typedef struct QState QState;
typedef struct { uint8_t *ptr; size_t len; int32_t ok; } QBuf;
QState *qcore_new(void);
void qcore_free(QState *s);
void qcore_buf_free(QBuf b);
int64_t qcore_feed(QState *s, const uint8_t *text, size_t len, size_t *used);
uint64_t qcore_phi(const QState *s);
uint64_t qcore_count(const QState *s);
uint64_t qcore_damaged(const QState *s);
QBuf qcore_state(const QState *s, int64_t n);
QBuf qcore_commit(const QState *s, const uint8_t *by, size_t by_len, const uint8_t *changes, size_t changes_len,
                  const uint8_t *labels, size_t labels_len, int64_t t);
QBuf qcore_undo(const QState *s, const uint8_t *by, size_t by_len, const uint8_t *id, size_t id_len,
                const uint8_t *labels, size_t labels_len, int64_t t);
QBuf qcore_restore(const QState *s, const uint8_t *by, size_t by_len, const uint8_t *name, size_t name_len,
                   const uint8_t *labels, size_t labels_len, int64_t t);
void qcore_sky(uint8_t *out, size_t w, size_t h, uint32_t top, uint32_t bottom);
void qcore_present(uint8_t *out, size_t out_stride, const uint8_t *page, size_t page_stride,
                   const uint8_t *sky, size_t sky_stride, size_t w, size_t h, int32_t mode);
void qcore_shade(uint8_t *page, size_t stride, size_t w, size_t h, uint8_t light);
void qcore_grow(uint8_t *out, size_t out_stride, const uint8_t *picture, size_t picture_stride, int32_t w, int32_t h,
                const int32_t *from, const int32_t *to, int32_t radius, uint32_t seen);
void qcore_blur(uint8_t *out, size_t stride, size_t w, size_t h, float sigma, const int32_t *spans);
]]

local ffi, lib

--- Loads the library once. path: another file than the one of the app. Returns true, or nil + why.
function QCore.load(path)
    if lib then return true end
    local ok, res = pcall(function()
        ffi = require("ffi")
        local l = ffi.load(path or "qcore")
        ffi.cdef(QCore.CDEF)
        return l
    end)
    if not ok then return nil, tostring(res) end
    lib = res
    return true
end

--- The part that puts the gradient under what is painted (ui/sky.lua): functions for Blitbuffers of four bytes a pixel.
-- nil and why when this APK's kernel is older than they are.
function QCore.screen()
    local ok, why = QCore.load(os.getenv("QCORE_LIB"))
    if not ok then return nil, why end
    local sky, present, shade
    ok, why = pcall(function() sky, present, shade = lib.qcore_sky, lib.qcore_present, lib.qcore_shade end)
    if not ok then return nil, tostring(why) end
    local function at(bb, x, y) return ffi.cast("uint8_t *", bb.data) + tonumber(bb.stride) * y + 4 * x end
    return {
        sky = function(bb, top, bottom) sky(at(bb, 0, 0), bb.w, bb.h, top, bottom) end,
        present = function(out, page, under, x, y, w, h, mode)
            if w > 0 and h > 0 then
                present(at(out, x, y), out.stride, at(page, x, y), page.stride, at(under, x, y), under.stride, w, h, mode)
            end
        end,
        shade = function(bb, x, y, w, h, light) shade(at(bb, x, y), bb.stride, w, h, light) end,
    }
end

--- grow(out, picture, from, to, radius, seen) for two Blitbuffers of the same size, four bytes a pixel; or nil.
function QCore.grow()
    if not QCore.load(os.getenv("QCORE_LIB")) then return end
    local ok, grow = pcall(function() return lib.qcore_grow end)
    if not ok then return end
    local a, b = ffi.new("int32_t[4]"), ffi.new("int32_t[4]")
    return function(out, picture, from, to, radius, seen)
        a[0], a[1], a[2], a[3] = from.x, from.y, from.w, from.h
        b[0], b[1], b[2], b[3] = to.x, to.y, to.w, to.h
        grow(ffi.cast("uint8_t *", out.data), out.stride, ffi.cast("uint8_t *", picture.data), picture.stride, out.w, out.h,
            a, b, radius, math.floor(seen * 256 + 0.5))
    end
end

--- blur(bb, x, y, w, h, sigma, spans) in place, for a Blitbuffer of four bytes a pixel, or nil. spans: nil, or an int32_t array
-- with x0, x1 for each row, counted from x.
function QCore.blur()
    if not QCore.load(os.getenv("QCORE_LIB")) then return end
    local ok, blur = pcall(function() return lib.qcore_blur end)
    if not ok then return end
    return function(bb, x, y, w, h, sigma, spans)
        blur(ffi.cast("uint8_t *", bb.data) + tonumber(bb.stride) * y + 4 * x, bb.stride, w, h, sigma, spans)
    end
end

--- A new, empty state. Call free() when done.
---------------------------------------------------------------- a second Lua in this program (functions/corridorOwn.function)

local LUA = [[
typedef struct lua_State lua_State;
lua_State *luaL_newstate(void);
void luaL_openlibs(lua_State *L);
void lua_close(lua_State *L);
int luaL_loadbuffer(lua_State *L, const char *s, size_t n, const char *name);
int lua_pcall(lua_State *L, int nargs, int nresults, int errfunc);
void lua_getfield(lua_State *L, int index, const char *k);
const char *lua_tolstring(lua_State *L, int index, size_t *n);
void lua_pushlstring(lua_State *L, const char *s, size_t n);
void lua_settop(lua_State *L, int index);
]]
local GLOBALS, DOOR = -10002, "const char *(*)(const char *, size_t, size_t *)"
local lua, length, door, answer, served

local Inner = {} -- one of them
Inner.__index = Inner

-- What lies on top, as text; it is taken off.
local function top(L)
    local p = lua.lua_tolstring(L, -1, length)
    local text = p ~= nil and ffi.string(p, length[0]) or ""
    lua.lua_settop(L, -2)
    return text
end

--- Calls the global function `name`, or what was loaded, with one text. Returns true and its text, or false and the error.
-- Never compiled: the other side calls back.
function Inner:call(name, text)
    if name then lua.lua_getfield(self.L, GLOBALS, name) end
    lua.lua_pushlstring(self.L, text, #text)
    local ok = lua.lua_pcall(self.L, 1, 1, 0) == 0
    return ok, top(self.L)
end
jit.off(Inner.call)

--- Reads a program, to be called next. nil and why when it is not one.
function Inner:load(code, name)
    if lua.luaL_loadbuffer(self.L, code, #code, "@" .. name) == 0 then return true end
    return nil, top(self.L)
end

function Inner:free() if self.L then lua.lua_close(self.L) self.L = nil end end

--- An interpreter that shares nothing with this one. serve(text) -> text answers what any of them asks through `door`.
-- Returns it, or nil and why.
-- Without serve (a guard or a calculation that asks nothing) the door stays that of whoever gave one, whoever came first.
function QCore.inner(serve)
    served = serve or served
    if not lua then
        ffi = require("ffi")
        ffi.cdef(LUA)
        length = ffi.new("size_t[1]")
        if pcall(function() return ffi.C.luaL_newstate end) then lua = ffi.C else lua = ffi.load("libluajit.so") end
        door = ffi.cast(DOOR, function(p, n, size)
            answer = served and served(ffi.string(p, n)) or "" -- kept until the other side has read it
            size[0] = #answer
            return answer
        end)
    end
    local L = lua.luaL_newstate()
    if L == nil then return nil, "no memory" end
    lua.luaL_openlibs(L)
    return setmetatable({ L = L, door = QCore.address(door) }, Inner)
end

--- In there: fn(text) -> text, which asks the outer one.
function QCore.outer(address)
    ffi = require("ffi")
    local ask, size = ffi.cast(DOOR, ffi.cast("uintptr_t", address)), ffi.new("size_t[1]")
    return function(text) return ffi.string(ask(text, #text, size), size[0]) end
end

--- An address as a number that both understand, and the picture that lies there.
function QCore.address(p) return ffi.cast("uint64_t", ffi.cast("uintptr_t", p)) end
function QCore.picture(address, stride, w, h, kind)
    return require("ffi/blitbuffer").new(w, h, kind, ffi.cast("uint8_t *", ffi.cast("uintptr_t", address)), stride)
end

function QCore.new() return setmetatable({ s = lib.qcore_new(), used = ffi.new("size_t[1]") }, QCore) end

function QCore:free()
    if self.s then lib.qcore_free(self.s) end
    self.s = nil
end

local function take(b)
    local text, ok = ffi.string(b.ptr, b.len), b.ok == 1
    lib.qcore_buf_free(b)
    if ok then return text end
    return nil, text
end

--- Log text in. Returns new changes, bytes used, damaged lines so far.
function QCore:feed(text)
    local fresh = tonumber(lib.qcore_feed(self.s, text, #text, self.used))
    if fresh < 0 then error("kernel error") end
    return fresh, tonumber(self.used[0]), tonumber(lib.qcore_damaged(self.s))
end

function QCore:phi() return tonumber(lib.qcore_phi(self.s)) end
function QCore:count() return tonumber(lib.qcore_count(self.s)) end

--- The state as JSON: now, or after the first n changes.
function QCore:state(n) return take(lib.qcore_state(self.s, n or -1)) end

-- Reads the new lines back in, as a caller does after appending them to its file.
function QCore:written(text, why)
    if text then self:feed(text) end
    return text, why
end

--- These return the lines to append ("" when nothing changes), or nil + why.
function QCore:commit(by, changes, labels, t)
    local c, l = QState.encode(changes), QState.encode(labels or {})
    return self:written(take(lib.qcore_commit(self.s, by, #by, c, #c, l, #l, t or -1)))
end

function QCore:undo(by, id, labels, t)
    local l = QState.encode(labels or {})
    id = id or ""
    return self:written(take(lib.qcore_undo(self.s, by, #by, id, #id, l, #l, t or -1)))
end

function QCore:restore(by, name, labels, t)
    local l = QState.encode(labels or {})
    return self:written(take(lib.qcore_restore(self.s, by, #by, name, #name, l, #l, t or -1)))
end

---------------------------------------------------------------- the check

local function memoryFs(files)
    return {
        read = function(p, from) return (files[p] or ""):sub((from or 0) + 1) end,
        append = function(p, s) files[p] = (files[p] or "") .. s end,
        size = function(p) return files[p] and #files[p] end,
        mkdir = function() end,
        list = function()
            local out = {}
            for p in pairs(files) do out[#out + 1] = p:match("[^/]+$") end
            table.sort(out)
            return out
        end,
    }
end

--[[--
Replays a store's log in both versions, then runs the same commands in both. All of it on a copy
in memory: nothing is written. Returns a report, or nil + the first difference.
]]
function QCore.compare(store)
    local files, texts = {}, {}
    for _, name in ipairs(store.fs.list(store.dir) or {}) do
        if name:match("%.jsonl$") then
            local text = store.fs.read(store.dir .. "/" .. name, 0) or ""
            -- an own last line without its end would be closed by the next command
            if name == store.instance .. ".jsonl" and not text:find("\n$") then text = text .. "\n" end
            texts[#texts + 1] = text
            files["/log/" .. name] = texts[#texts]
        end
    end
    local clock = os.clock()
    local a = QState.open(memoryFs(files), { dir = "/log", instance = store.instance })
    local lua_time = os.clock() - clock
    clock = os.clock()
    local b = QCore.new()
    for _, text in ipairs(texts) do b:feed(text) end
    local rust_time = os.clock() - clock
    local count = #a.hist

    local function same(what, x, y)
        if x ~= y then error({ what .. ":\nLua  " .. tostring(x):sub(1, 300) .. "\nRust " .. tostring(y):sub(1, 300) }) end
    end
    local function states(what)
        same(what .. ", number of changes", #a.hist, b:count())
        same(what .. ", phi", a.phi, b:phi())
        same(what .. ", state", QState.encode(a.state), (b:state()))
    end
    local function lines(recs, why)
        if not recs then return why end
        local out = {}
        for i, r in ipairs(recs) do out[i] = QState.line(r) .. "\n" end
        return table.concat(out)
    end
    local function rust(text, why) return text or why end
    local ok, res = pcall(function()
        states("log")
        same("damaged lines", a.damaged, select(3, b:feed("")))
        for _, n in ipairs({ math.floor(count / 3), math.floor(count / 2) }) do
            same("state after " .. n .. " changes", QState.encode(a:at(n)), (b:state(n)))
        end
        local by = store.instance
        same("undo", lines(a:undo()), rust(b:undo(by)))
        same("snapshot", lines(a:mark("kernelCheck")), rust(b:commit(by, { { op = "mark", path = "kernelCheck" } })))
        local change = {
            { op = "set", path = "kernelCheck.a", new = { text = "سلام \"\\\n\1", number = 0.1, list = { 1, true, {} } } },
            { op = "splice", path = "kernelCheck.b", new = { "one", "two", "three" } },
            { op = "splice", path = "kernelCheck.b", at = 1, remove = 1, new = { 2 } },
        }
        same("commit", lines(a:commit(change, { say = "check" })), rust(b:commit(by, change, { say = "check" })))
        same("restore", lines(a:restore(a:marks()[#a:marks()])), rust(b:restore(by, "kernelCheck")))
        same("undo of the restore", lines(a:undo()), rust(b:undo(by)))
        states("commands")
    end)
    b:free()
    if not ok then return nil, type(res) == "table" and "the kernel differs in " .. res[1] or tostring(res) end
    return ("the Rust kernel gives the same as Lua: %d changes, %d damaged lines. Reading the log: Lua %.0f ms, Rust %.0f ms")
        :format(count, a.damaged, lua_time * 1000, rust_time * 1000)
end

--- A thread of its own with a second Lua in it, for long calculations (apps/kos/calc.lua). nil and why when this device gives none.
--     t:give(text)       { module, name, args, count } encoded: the work begins
--     t:take()           the encoded answer once it is there, else nil
--     t:how()            done, total or nil, step or nil; nil when the work hasn't said
--     t:stop()           it ends at its next progress()
local SHARED = [[
typedef struct {
    uint64_t lock[16], bell[16];
    int32_t state, cancel; /* 0 nothing, 1 to do, 2 at work, 3 done */
    size_t n, m;
    char *in, *out;
    double done, total;
    char step[160];
} UniosCalc;
int uniosLock(void *) __asm__("pthread_mutex_lock");
int uniosUnlock(void *) __asm__("pthread_mutex_unlock");
int uniosRing(void *) __asm__("pthread_cond_signal");
void *uniosKeep(size_t, size_t) __asm__("calloc");
void uniosDrop(void *) __asm__("free");
]]

-- What runs in the other Lua. Gets the address of the struct in two halves and where modules lie; gives back the address of the thread's function.
local THREAD = [=[
local ffi = require("ffi")
ffi.cdef[[
]=] .. SHARED .. [=[
int uniosWait(void *, void *) __asm__("pthread_cond_wait");
]]
local C, buffer = ffi.C, require("string.buffer")
return function(text)
    local high, low, path = text:match("^(%d+) (%d+) (.*)$")
    local S = ffi.cast("UniosCalc *", ffi.cast("uintptr_t", ffi.cast("uint64_t", tonumber(high)) * 4294967296ULL + tonumber(low)))
    package.path = path
    local function progress(done, total, step)
        if S.cancel == 1 then error("cancelled", 0) end
        S.done, S.total = done or -1, total or -1
        if step then step = tostring(step):sub(1, 158) ffi.copy(S.step, step, #step + 1) end
    end
    local function work(job)
        local f = require(job.module)[job.name]
        job.args[job.count + 1] = progress
        return f(unpack(job.args, 1, job.count + 1))
    end
    local function thread()
        C.uniosLock(S.lock)
        while true do
            while S.state ~= 1 do C.uniosWait(S.bell, S.lock) end
            S.state = 2
            C.uniosUnlock(S.lock)
            local ok, result = pcall(function() return work(buffer.decode(ffi.string(S["in"], S.n))) end)
            local good, out = pcall(buffer.encode, { ok = ok, result = ok and result or nil, why = not ok and tostring(result) or nil })
            if not good then out = buffer.encode({ ok = false, why = out }) end
            C.uniosLock(S.lock)
            S.out = C.uniosKeep(#out + 1, 1)
            ffi.copy(S.out, out, #out)
            S.m, S.state = #out, 3
        end
    end
    jit.off(thread)
    UNIOS_THREAD = ffi.cast("void *(*)(void *)", thread) -- kept: a global of this Lua
    return ("%.0f"):format(tonumber(ffi.cast("uintptr_t", UNIOS_THREAD)))
end
]=]

local Thread = {}
Thread.__index = Thread

function QCore.thread()
    local t = setmetatable({}, Thread)
    local ok, why = pcall(function()
        local F = require("ffi")
        F.cdef(SHARED .. [[ int uniosCalcThread(uint64_t *, void *, void *, void *) __asm__("pthread_create"); ]])
        local C = F.C
        local other = assert(QCore.inner())
        assert(other:load("return (function() " .. THREAD .. " end)()(...)", "calc"))
        local s = F.cast("UniosCalc *", C.uniosKeep(1, F.sizeof("UniosCalc"))) -- zeros are an open lock; never given back
        assert(s ~= nil, "no memory")
        local v = F.cast("uint64_t", F.cast("uintptr_t", s))
        local fine, at = other:call(nil, ("%.0f %.0f %s"):format(tonumber(v / 4294967296ULL), tonumber(v % 4294967296ULL), package.path))
        assert(fine and tonumber(at), at)
        t.other, t.id = other, F.new("uint64_t[1]") -- kept as long as the thread
        assert(C.uniosCalcThread(t.id, nil, F.cast("void *", F.cast("uintptr_t", tonumber(at))), nil) == 0, "no thread")
        t.F, t.C, t.S = F, C, s
    end)
    if not ok then return nil, tostring(why) end
    return t
end

function Thread:give(text)
    local F, C, S = self.F, self.C, self.S
    C.uniosLock(S.lock)
    S["in"] = C.uniosKeep(#text + 1, 1)
    F.copy(S["in"], text, #text)
    S.n, S.cancel, S.done, S.total, S.step[0], S.state = #text, 0, -1, -1, 0, 1
    C.uniosRing(S.bell)
    C.uniosUnlock(S.lock)
end

function Thread:take()
    local C, S, text = self.C, self.S, nil
    C.uniosLock(S.lock)
    if S.state == 3 then
        text = self.F.string(S.out, S.m)
        C.uniosDrop(S.out) C.uniosDrop(S["in"])
        S.out, S["in"], S.state = nil, nil, 0
    end
    C.uniosUnlock(S.lock)
    return text
end

function Thread:how()
    local S = self.S
    if S.done < 0 then return end
    local step = self.F.string(S.step)
    return S.done, S.total >= 0 and S.total or nil, step ~= "" and step or nil
end

function Thread:stop() self.S.cancel = 1 end

return QCore
