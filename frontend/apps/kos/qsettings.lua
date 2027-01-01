-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
QSettings: every setting lives in Q and reaches every other Q.

Rule (Masih, 2026-12-17): "every setting and shared preference, all should be saved as the Q itself";
a change made in one Q propagates to all the Qs.

How:
  * Each change to a settings file (settings.reader.lua, settings/*.lua) is one line in this
    instance's append-only journal  Q/.q/settings/<instanceId>.qset :
        <t>\t<seq>\t<instance>\t<file>\t<key>\t<set|del>\t<value as one-line Lua>
    Only this instance writes its file, so no transport (rclone, Q sync, cable) can conflict.
  * Every Q reads all journals; per (file, key) the newest line wins (t, then seq, then instance).
    A winner from another instance that is newer than what this instance has gets applied, in memory
    if that settings file is open (so its own flush does not undo it), else in the file.
  * Device-local keys and caches never travel (LOCAL_KEYS, LOCAL_FILES): the Q instance id, the Q root,
    screen/dpi/window values, last opened file, hash caches, cursors ...
  * First run: the current state is journaled once with t = the file's modification time, so a new Q
    gets everything and the more recently edited copy wins key by key.
  * What this instance has applied: Q/.q/sessions/<instanceId>/settings_applied.lua (per instance).

Switch: G_reader_settings "q_settings_sync" (default on; device-local).
Two steps: hook() right after G_reader_settings is opened (reader.lua) records changes from the very
first flush; start(root, instance) (qsettings.koplugin) writes them to Q and applies other Qs' changes.
Pure parts (serialize, parse, diff, line, parseLine, merge, isLocalKey, relFile, pending) are tested on a PC
in tools/corridor/qsettings_test.lua.
]]
local QSettings = {}

QSettings.LOCAL_KEYS = {
    "^q_instance_id$", "^q_root$", "^q_settings_sync$", "^device_id$",
    "^last", "^home_dir$", "dpi", "^screen_", "^window_", "frontlight", "^dev_",
    "migration", "_shown_version$", "^quickstart", "^kosync", "^gestures_alm_hold_corners$", "^extra_plugin_paths$",
    "^kos_telegram", "^kos_rest_tokens$", "^kos_rest_clients$", -- keys to this device
    "^kos_drive", "_token$", "_api_key$", "password", "secret",
}
QSettings.LOCAL_FILES = { "cache", "cursor", "heatmap", "history", "%.old$", "^settings/q_" }

--- A value that holds a password or a key somewhere inside (a list of servers, say) stays on its device.
local function hasSecret(v, depth)
    if type(v) ~= "table" or depth > 8 then return false end
    for k, x in pairs(v) do
        if type(k) == "string" and type(x) == "string" and x ~= "" then
            k = k:lower()
            if k:find("password") or k:find("secret") or k:find("token") or k:find("api_?key") then return true end
        end
        if hasSecret(x, depth + 1) then return true end
    end
    return false
end
QSettings.hasSecret = function(v) return hasSecret(v, 0) end

local known = {} -- key -> what came out: a journal names the same few keys thousands of times
function QSettings.isLocalKey(key)
    if type(key) ~= "string" then return true end
    local is = known[key]
    if is == nil then
        is = key:find("[\t\n\r]") ~= nil
        for _, p in ipairs(QSettings.LOCAL_KEYS) do is = is or key:find(p) ~= nil end
        known[key] = is
    end
    return is
end

--- Path of a settings file relative to the data dir, or nil if it is not a shared settings file.
function QSettings.relFile(path, data_dir)
    if type(path) ~= "string" or type(data_dir) ~= "string" then return nil end
    path, data_dir = path:gsub("\\", "/"), data_dir:gsub("\\", "/"):gsub("/+$", "")
    if path:sub(1, #data_dir + 1) ~= data_dir .. "/" then return nil end
    local rel = path:sub(#data_dir + 2)
    if not (rel == "settings.reader.lua" or rel:match("^settings/[^/]+%.lua$")) then return nil end
    for _, p in ipairs(QSettings.LOCAL_FILES) do
        if rel:find(p) then return nil end
    end
    return rel
end

-- One-line Lua literal, keys sorted, so equal values serialize equally.
local function ser(v, depth)
    local t = type(v)
    if t == "string" then
        return (string.format("%q", v):gsub("\\\n", "\\n"):gsub("\r", "\\r"))
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "0" end
        if math.floor(v) == v and math.abs(v) < 2^53 then return string.format("%d", v) end
        return string.format("%.17g", v)
    elseif t == "boolean" then
        return tostring(v)
    elseif t == "table" then
        if depth > 32 then return "{}" end
        local keys = {}
        for k in pairs(v) do
            local kt = type(k)
            if kt == "string" or kt == "number" then keys[#keys + 1] = k end
        end
        table.sort(keys, function(a, b)
            if type(a) == type(b) then return a < b end
            return type(a) == "number"
        end)
        local parts = {}
        for _, k in ipairs(keys) do
            local val = ser(v[k], depth + 1)
            if val then parts[#parts + 1] = "[" .. ser(k, depth + 1) .. "]=" .. val end
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return nil -- functions, userdata: not settings
end

function QSettings.serialize(v) return ser(v, 0) end

function QSettings.parse(s)
    local chunk
    if setfenv then
        chunk = loadstring("return " .. s, "qset")
        if chunk then setfenv(chunk, {}) end
    else
        chunk = load("return " .. s, "qset", "t", {})
    end
    if not chunk then return nil, false end
    local ok, v = pcall(chunk)
    return v, ok
end

--- Changed top-level keys between two data tables: { {key, op = "set"|"del", value}, ... } sorted by key.
function QSettings.diff(old, new)
    old, new = old or {}, new or {}
    local keys, seen = {}, {}
    for k in pairs(old) do if not seen[k] then seen[k] = true; keys[#keys + 1] = k end end
    for k in pairs(new) do if not seen[k] then seen[k] = true; keys[#keys + 1] = k end end
    local changes = {}
    for _, k in ipairs(keys) do
        if type(k) == "string" and not QSettings.isLocalKey(k) then
            local a, b = ser(old[k], 0), ser(new[k], 0)
            if a ~= b then
                if new[k] == nil then
                    changes[#changes + 1] = { key = k, op = "del" }
                elseif b and not hasSecret(new[k], 0) then
                    changes[#changes + 1] = { key = k, op = "set", value = new[k] }
                end
            end
        end
    end
    table.sort(changes, function(x, y) return x.key < y.key end)
    return changes
end

function QSettings.line(e)
    return table.concat({ string.format("%d", e.t), string.format("%d", e.seq), e.instance, e.file, e.key, e.op,
        e.op == "set" and ser(e.value, 0) or "" }, "\t")
end

function QSettings.parseLine(s)
    local t, seq, instance, file, key, op, value = s:match("^(%d+)\t(%d+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t(%a+)\t?(.*)$")
    if not t or (op ~= "set" and op ~= "del") then return nil end
    local e = { t = tonumber(t), seq = tonumber(seq), instance = instance, file = file, key = key, op = op }
    if op == "set" then
        local v, ok = QSettings.parse(value)
        if not ok then return nil end
        e.value = v
    end
    return e
end

--- Sortable stamp of an entry: later = larger string.
function QSettings.stamp(e)
    return string.format("%016d.%010d.%s", e.t, e.seq, e.instance)
end

--- Journals of the former second instance. Its settings were merged into the one KOReader, whose own values win
-- (koreaderunify.lua); replaying its newer journal would undo that.
function QSettings.isRetired(instance)
    return type(instance) == "string" and instance:find("-koreadersecondinstance-", 1, true) ~= nil
end

--- Lines (any order, any instances) -> winners: id ("file\0key") -> entry with the largest stamp. win: the winners so far, when there are any.
function QSettings.merge(lines, win)
    win = win or {}
    for _, s in ipairs(lines) do
        local e = type(s) == "table" and s or QSettings.parseLine(s)
        if e and not QSettings.isLocalKey(e.key) and not QSettings.isRetired(e.instance) then
            local id = e.file .. "\0" .. e.key
            local cur = win[id]
            if not cur or QSettings.stamp(e) > QSettings.stamp(cur) then win[id] = e end
        end
    end
    return win
end

--- Winners from other instances that are newer than what this instance has: sorted list.
function QSettings.pending(winners, applied, me)
    local out = {}
    for id, e in pairs(winners) do
        if e.instance ~= me then
            local have = applied[id]
            if not have or have < QSettings.stamp(e) then out[#out + 1] = e end
        end
    end
    table.sort(out, function(a, b) return QSettings.stamp(a) < QSettings.stamp(b) end)
    return out
end

---------------------------------------------------------------------------------------------------
-- Runtime (KOReader). Everything below touches files; every entry point is wrapped in pcall.

local state = {
    hooked = false, started = false,
    open = setmetatable({}, { __mode = "v" }),  -- path -> LuaSettings object
    snap = {},                                   -- path -> serialized copy of each key (what Q has seen)
    queue = {},                                  -- entries recorded before start()
    seq = 0,
    clock = 0,                                   -- hybrid clock (ms): never behind anything seen
}
QSettings._state = state

-- Hybrid logical clock in milliseconds: wall time, but always past every change seen from any Q,
-- so a change made after seeing another one wins even if the two clocks disagree.
local function now()
    state.clock = math.max(os.time() * 1000, state.clock + 1)
    return state.clock
end
local function observe(t) if t and t > state.clock then state.clock = t end end
QSettings._observe = observe
local SEEDED = "\0seeded"

local function snapshot(obj)
    local s = {}
    for k, v in pairs(obj.data or {}) do
        if type(k) == "string" then s[k] = ser(v, 0) end
    end
    return s
end

-- What changed since Q last saw this file, like diff(): the serialized values are compared as they are, nothing is parsed again.
local function changesOf(was, is, data)
    local out = {}
    for k, v in pairs(is) do
        if was[k] ~= v and not QSettings.isLocalKey(k) and not hasSecret(data[k], 0) then out[#out + 1] = { key = k, op = "set", value = data[k] } end
    end
    for k in pairs(was) do if data[k] == nil and not QSettings.isLocalKey(k) then out[#out + 1] = { key = k, op = "del" } end end
    table.sort(out, function(x, y) return x.key < y.key end)
    return out
end

local function enabled()
    return not G_reader_settings or G_reader_settings:nilOrTrue("q_settings_sync")
end

local function appendLines(path, lines)
    if #lines == 0 then return true end
    local f = io.open(path, "ab")
    if not f then return false end
    f:write(table.concat(lines, "\n"), "\n")
    f:close()
    return true
end

local function record(path, obj)
    if not enabled() then return end
    local rel = state.data_dir and QSettings.relFile(path, state.data_dir)
    if not rel then return end
    local is = snapshot(obj)
    local changes = changesOf(state.snap[path] or {}, is, obj.data or {})
    state.snap[path] = is
    for _, c in ipairs(changes) do
        state.seq = state.seq + 1
        local e = { t = now(), seq = state.seq, instance = state.instance or "?", file = rel,
                    key = c.key, op = c.op, value = c.value }
        table.insert(state.queue, e)
    end
    QSettings.flushQueue()
end

--- Step 1 (reader.lua, right after G_reader_settings is opened): watch every LuaSettings file.
function QSettings.hook(LuaSettings, data_dir, reader_settings)
    if state.hooked then return end
    state.hooked = true
    state.data_dir = data_dir
    state.LuaSettings = LuaSettings
    local orig_open, orig_flush = LuaSettings.open, LuaSettings.flush
    LuaSettings.open = function(self, file_path)
        local obj = orig_open(self, file_path)
        pcall(function()
            if obj and obj.file then
                state.open[obj.file] = obj
                state.snap[obj.file] = snapshot(obj)
            end
        end)
        return obj
    end
    LuaSettings.flush = function(self)
        local r, same = orig_flush(self)
        if self.file and not (same and state.snap[self.file]) then
            local ok, err = pcall(record, self.file, self)
            if not ok and state.logger then state.logger.warn("QSettings: record failed", err) end
        end
        return r, same
    end
    if reader_settings and reader_settings.file then
        state.open[reader_settings.file] = reader_settings
        state.snap[reader_settings.file] = snapshot(reader_settings)
    end
end

local function mkdirs(path)
    local lfs = require("libs/libkoreader-lfs")
    local acc = ""
    for part in path:gmatch("[^/]+") do
        acc = (acc == "" and (path:sub(1, 1) == "/" and "/" or "") or acc .. "/") .. part
        if lfs.attributes(acc, "mode") ~= "directory" then lfs.mkdir(acc) end
    end
end

--- What may leave this device of a journal: lines written before a key was known to be secret stay here.
function QSettings.shareable(text)
    local out = {}
    for l in text:gmatch("[^\n]+") do
        local e = QSettings.parseLine(l)
        if e and not QSettings.isLocalKey(e.key) and not hasSecret(e.value, 0) then out[#out + 1] = l end
    end
    return #out > 0 and table.concat(out, "\n") .. "\n" or ""
end

--- The folder of the journals and this device's name in it, once started.
function QSettings.place() if state.started then return state.root .. "/.q/settings", state.instance end end

function QSettings.journalPath(instance) return state.root .. "/.q/settings/" .. instance .. ".qset" end
function QSettings.appliedPath() return state.root .. "/.q/sessions/" .. state.instance .. "/settings_applied.lua" end

local function loadApplied()
    local ok, t = pcall(dofile, QSettings.appliedPath())
    return (ok and type(t) == "table") and t or {}
end

local function saveApplied(t)
    local parts = {}
    for id, st in pairs(t) do parts[#parts + 1] = "[" .. ser(id, 0) .. "]=" .. ser(st, 0) end
    table.sort(parts)
    local f = io.open(QSettings.appliedPath(), "wb")
    if f then f:write("return {\n", table.concat(parts, ",\n"), "\n}\n"); f:close() end
end

--- Writes queued local changes to this instance's journal (after start()).
function QSettings.flushQueue()
    if not state.started or #state.queue == 0 then return end
    local lines, applied = {}, state.applied
    for _, e in ipairs(state.queue) do
        e.instance = state.instance
        lines[#lines + 1] = QSettings.line(e)
        applied[e.file .. "\0" .. e.key] = QSettings.stamp(e)
    end
    if appendLines(QSettings.journalPath(state.instance), lines) then
        state.queue = {}
        saveApplied(applied)
    end
end

-- Journals only grow: what was read once is not read again (on Android, coming back to UniOS took longest here: 2027-01-01).
-- Returns the new lines; second: true when everything was read anew, because a journal is not the one it was.
local function readJournals()
    local lfs = require("libs/libkoreader-lfs")
    local dir = state.root .. "/.q/settings"
    local lines, seen = {}, state.seen or {}
    state.seen = seen
    if lfs.attributes(dir, "mode") ~= "directory" then return lines end
    for name in lfs.dir(dir) do
        if name:match("%.qset$") then
            local was = seen[name] or { at = 0, last = "" }
            local f = (lfs.attributes(dir .. "/" .. name, "size") or 0) ~= was.at and io.open(dir .. "/" .. name, "rb")
            if f then
                f:seek("set", was.at - #was.last)
                if (f:read(#was.last) or "") ~= was.last then -- shorter or written anew
                    f:close()
                    state.seen = nil
                    return (readJournals()), true
                end
                local text = f:read("*a") or ""
                f:close()
                for l in text:gmatch("[^\n]+") do lines[#lines + 1] = l end
                local whole = text:match("^.*\n") or "" -- a line that is still being written is read once more
                if whole ~= "" then seen[name] = { at = was.at + #whole, last = whole:sub(-200) } end
            end
        end
    end
    return lines
end

local function applyOne(e)
    local path = state.data_dir .. "/" .. e.file
    if QSettings.relFile(path, state.data_dir) ~= e.file or e.file:find("..", 1, true) then return end -- never outside the settings
    local obj = state.open[path]
    if not obj then
        obj = state.LuaSettings:open(path)
    end
    if e.op == "set" then obj.data[e.key] = e.value else obj.data[e.key] = nil end
    -- the value came from Q: update the snapshot first so this flush does not journal it again
    state.snap[path] = state.snap[path] or {}
    state.snap[path][e.key] = e.op == "set" and ser(e.value, 0) or nil
    obj:flush()
    return e.file
end

--- Applies newer changes from other Qs. Returns how many settings changed.
function QSettings.applyRemote()
    if not state.started or not enabled() then return 0 end
    local lines, anew = readJournals()
    if #lines == 0 and not anew and state.winners and not state.again then return 0 end
    state.again = nil
    local winners = QSettings.merge(lines, not anew and state.winners or nil)
    state.winners = winners
    for _, e in pairs(winners) do observe(e.t) end
    local todo = QSettings.pending(winners, state.applied, state.instance)
    local open = {}
    for _, e in ipairs(todo) do open[e] = true end
    for _, e in pairs(winners) do if not open[e] then e.value = nil end end -- only its time is still needed
    local changed = 0
    for _, e in ipairs(todo) do
        local ok, err = pcall(applyOne, e)
        if ok then
            state.applied[e.file .. "\0" .. e.key] = QSettings.stamp(e)
            e.value = nil
            changed = changed + 1
        else
            state.again = true
            if state.logger then state.logger.warn("QSettings: could not apply", e.file, e.key, err) end
        end
    end
    if changed > 0 then saveApplied(state.applied) end
    return changed
end

-- First run of this instance: journal the whole current state once, t = file modification time.
-- Marked in this instance's own applied file (in Q, per instance), not in the shared settings.
local function seedOnce()
    if state.applied[SEEDED] then return end
    local lfs = require("libs/libkoreader-lfs")
    local files = { state.data_dir .. "/settings.reader.lua" }
    local sdir = state.data_dir .. "/settings"
    if lfs.attributes(sdir, "mode") == "directory" then
        for name in lfs.dir(sdir) do
            if name:match("%.lua$") then files[#files + 1] = sdir .. "/" .. name end
        end
    end
    -- files that were merged on the way to one KOReader keep the time they had before
    local ok_u, unified = pcall(function() return require("koreaderunify").load(state.data_dir) end)
    local mtimes = ok_u and unified.mtimes or {}
    local lines = {}
    for _, path in ipairs(files) do
        local rel = QSettings.relFile(path, state.data_dir)
        if rel then
            local obj = state.open[path] or state.LuaSettings:open(path)
            local t = (mtimes[rel] or lfs.attributes(path, "modification") or 0) * 1000
            for _, c in ipairs(QSettings.diff({}, obj.data)) do
                state.seq = state.seq + 1
                local e = { t = t, seq = state.seq, instance = state.instance, file = rel,
                            key = c.key, op = c.op, value = c.value }
                lines[#lines + 1] = QSettings.line(e)
                local id = rel .. "\0" .. c.key
                if not state.applied[id] then state.applied[id] = QSettings.stamp(e) end
            end
            state.snap[path] = snapshot(obj)
        end
    end
    if appendLines(QSettings.journalPath(state.instance), lines) then
        state.applied[SEEDED] = "1"
        saveApplied(state.applied)
    end
end

--- Step 2 (qsettings.koplugin): Q root and this instance's id are known now.
--- Takes keys and passwords that an earlier UniOS wrote into this device's journal out of it, so that no way of syncing
-- (Drive, Wi-Fi, rclone) can carry them on. The settings themselves stay as they are.
local function clean()
    local path = QSettings.journalPath(state.instance)
    local f = io.open(path, "rb")
    if not f then return end
    local text = f:read("*a")
    f:close()
    local good = QSettings.shareable(text)
    if good == text then return end
    f = io.open(path .. ".new", "wb")
    if not f then return end
    local ok = f:write(good)
    if f:close() and ok then os.rename(path .. ".new", path) end
end

function QSettings.start(root, instance, logger)
    if state.started or not state.hooked then return false end
    state.root, state.instance, state.logger = root, instance, logger
    mkdirs(root .. "/.q/settings")
    mkdirs(root .. "/.q/sessions/" .. instance)
    state.applied = loadApplied()
    state.seq = math.max(state.seq, os.time() % 100000)
    state.started = true
    clean()
    if enabled() then
        seedOnce()
        QSettings.flushQueue()
        local n = QSettings.applyRemote()
        if logger then logger.info("QSettings: started as", instance, "applied", n, "setting(s) from other Qs") end
    end
    return true
end

function QSettings.started() return state.started end

return QSettings
