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

--- A new, empty state. Call free() when done.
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

return QCore
