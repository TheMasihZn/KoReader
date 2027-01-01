-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One KOReader: brings the data of every former "second instance" into KOReader's own default folder.

UniOS used to run as a separate KOReader with its own data folder (koreadersecondinstance). Now there is one
folder, <storage>/koreader, the one a plain KOReader uses, and its settings and plugins are followed.

What run(target, sources) does, once per source folder, before any settings file is opened:
  * Nothing is ever moved or deleted in a source, and no file of the target is replaced by another file.
  * A file the target does not have is copied. A plugin (*.koplugin), a book's sidecar (*.sdr), overrides/ and
    packages/ are copied whole or not at all, so two versions never mix.
  * settings.reader.lua, defaults.custom.lua, settings/*.lua: the target's value wins; a key only the source has
    is added. Text values that point into the source folder point into the target afterwards.
  * history.lua and settings/collection.lua: the books of both lists.
  * Every target file that gets merged is first kept as <file>.before-unify.
  * Settings and history come first. Lost while they were saved, they come from the copy beside them (.old).
  * Files over BIG bytes (dictionaries, fonts), and all after the first AT_START bytes, are listed as pending; finish() copies them after start-up.
    After AT_TIME seconds the folders in LATER wait too, except corridors' settings and history. All else must be there at once:
    UniOS would make a new one (permissions, lists, looks), and that would win over the user's.
What was done is written to <target>/unified.lua, so a source is read only once. Ended in the middle, or without the settings
(sources[source] is nil then, and the old folder has to be used once more), it goes on at the next start.

Needs only an lfs-like module, so tools/corridor/unify_test.lua runs it on a PC.
]]
local Unify = {
    MARKER = "unified.lua",
    BIG = 8 * 1024 * 1024,
    AT_START = 64 * 1024 * 1024, -- start-up copies at most this much: Android closes an app that is stuck for long
    AT_TIME = 6, -- seconds: small files take long too (1700 of them ten minutes on an emulator), and nothing is seen meanwhile
}

-- Not data: caches, logs, downloads. "Q" is a whole Q folder: copying it would change which Q is used.
local SKIP_TOP = {
    cache = true, ota = true, clipboard = true, Q = true, [Unify.MARKER] = true,
    ["crash.log"] = true, ["kosDebug.log"] = true, ["kosTrace.log"] = true,
}
local WHOLE_TOP = { overrides = true, packages = true }
local FIRST = { ["settings.reader.lua"] = 1, ["defaults.custom.lua"] = 2, ["history.lua"] = 3, settings = 4 }
local LATER = { corridors = 10, data = 11, fonts = 12, screenshots = 13, source = 14 } -- many files, and none that UniOS makes at its start

local function mayWait(rel)
    return LATER[rel:match("^[^/]+")] and not (FIRST[rel:match("[^/]+$")] or rel:find("/settings/", 1, true))
end
-- Keys that say what was already done to one folder's files, or where that folder is.
local SKIP_KEYS = { gestures_alm_hold_corners = true, extra_plugin_paths = true }

-- Lua tables on disk ------------------------------------------------------------------------------

local function readTable(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    local env, chunk = { math = { huge = math.huge } }, nil
    if setfenv then
        chunk = loadstring(s, "@" .. path)
        if chunk then setfenv(chunk, env) end
    else
        chunk = load(s, "@" .. path, "t", env)
    end
    if not chunk then return nil end
    local ok, t = pcall(chunk)
    return ok and type(t) == "table" and t or nil
end

local function ser(v, indent)
    local t = type(v)
    if t == "string" then return (string.format("%q", v):gsub("\r", "\\r")) end
    if t == "number" then
        if v ~= v then return "0" end
        if v == math.huge then return "math.huge" elseif v == -math.huge then return "-math.huge" end
        if math.floor(v) == v and math.abs(v) < 2^53 then return string.format("%d", v) end
        return string.format("%.17g", v)
    end
    if t ~= "table" then return tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        if type(a) == type(b) and type(a) ~= "boolean" then return a < b end
        return type(a) == "number" and type(b) ~= "number"
    end)
    local pad, out = indent .. "    ", { "{\n" }
    for _, k in ipairs(keys) do
        out[#out + 1] = pad .. "[" .. ser(k, pad) .. "] = " .. ser(v[k], pad) .. ",\n"
    end
    out[#out + 1] = indent .. "}"
    return table.concat(out)
end

--- Writes next to the file and renames, so a full disk or a crash never leaves half a file.
local function writeTable(path, t)
    local tmp = path .. ".unifypart"
    local f = io.open(tmp, "wb")
    if not f then return false end
    local ok = f:write("return ", ser(t, ""), "\n")
    ok = f:close() and ok
    if ok and os.rename(tmp, path) then return true end
    os.remove(tmp)
    return false
end

-- Files -------------------------------------------------------------------------------------------

local function mode(fs, p) return (fs.attributes(p, "mode")) end

local function mkdirs(fs, path)
    if mode(fs, path) == "directory" then return true end
    local parent = path:match("^(.+)/[^/]+$")
    if parent and not mkdirs(fs, parent) then return false end
    fs.mkdir(path)
    return mode(fs, path) == "directory"
end

local function names(fs, dir)
    local out = {}
    for n in fs.dir(dir) do
        if n ~= "." and n ~= ".." then out[#out + 1] = n end
    end
    table.sort(out)
    return out
end

local function copyFile(fs, src, dst)
    local inf = io.open(src, "rb")
    if not inf then return false end
    local tmp = dst .. ".unifypart"
    local outf = io.open(tmp, "wb")
    if not outf then inf:close(); return false end
    local ok = true
    while ok do
        local chunk = inf:read(262144)
        if not chunk then break end
        ok = outf:write(chunk)
    end
    inf:close()
    ok = outf:close() and ok
    if ok and fs.attributes(tmp, "size") ~= fs.attributes(src, "size") then ok = false end
    if not (ok and os.rename(tmp, dst)) then os.remove(tmp); return false end
    -- keep the time: "newest wins" comparisons (history, settings in Q) must not see a copy as new
    local mtime = fs.attributes(src, "modification")
    if fs.touch and mtime then pcall(fs.touch, dst, mtime, mtime) end
    return true
end

-- Whole folder or nothing: filled under another name, renamed when complete.
local function copyWhole(fs, src, dst)
    local function fill(from, to)
        if not mkdirs(fs, to) then return false end
        for _, n in ipairs(names(fs, from)) do
            local a, b = from .. "/" .. n, to .. "/" .. n
            local ok
            if mode(fs, a) == "directory" then ok = fill(a, b) else ok = copyFile(fs, a, b) end
            if not ok then return false end
        end
        return true
    end
    local tmp = dst .. ".unifypart"
    return fill(src, tmp) and os.rename(tmp, dst) and true or false
end

-- Merging -----------------------------------------------------------------------------------------

local function startsWith(s, p) return s:sub(1, #p) == p end

--- Text that points into a source folder points into the target instead.
local function repoint(v, from, to)
    if type(v) == "string" then
        for _, p in ipairs(from) do
            if v == p or startsWith(v, p .. "/") then return to .. v:sub(#p + 1) end
        end
        return v
    elseif type(v) == "table" then
        local t = {}
        for k, x in pairs(v) do t[repoint(k, from, to)] = repoint(x, from, to) end
        return t
    end
    return v
end

--- Keys only `add` has go into `base`. Returns how many.
function Unify.mergeKeys(base, add)
    local n = 0
    for k, v in pairs(add) do
        if type(k) == "string" and base[k] == nil and not SKIP_KEYS[k] then
            base[k] = v
            n = n + 1
        end
    end
    return n
end

--- history.lua: list of { time, file }, newest first. The same book keeps its newest time.
function Unify.mergeHistory(base, add)
    local at, n = {}, 0
    for _, e in ipairs(base) do if type(e) == "table" and e.file then at[e.file] = e end end
    for _, e in ipairs(add) do
        if type(e) == "table" and e.file then
            local have = at[e.file]
            if not have then
                base[#base + 1] = e
                at[e.file] = e
                n = n + 1
            elseif (e.time or 0) > (have.time or 0) then
                have.time = e.time
                n = n + 1
            end
        end
    end
    table.sort(base, function(a, b)
        if (a.time or 0) ~= (b.time or 0) then return (a.time or 0) > (b.time or 0) end
        return tostring(a.file) < tostring(b.file)
    end)
    return n
end

--- collection.lua: { name = { { file, order }, ..., settings } }.
function Unify.mergeCollections(base, add)
    local n = 0
    for name, list in pairs(add) do
        if base[name] == nil then
            base[name] = list
            n = n + 1
        elseif type(base[name]) == "table" and type(list) == "table" then
            local seen, order = {}, 0
            for _, e in ipairs(base[name]) do
                if type(e) == "table" then
                    if e.file then seen[e.file] = true end
                    order = math.max(order, tonumber(e.order) or 0)
                end
            end
            for _, e in ipairs(list) do
                if type(e) == "table" and e.file and not seen[e.file] then
                    seen[e.file] = true
                    order = order + 1
                    e.order = order
                    table.insert(base[name], e)
                    n = n + 1
                end
            end
        end
    end
    return n
end

local function mergerFor(rel)
    if rel == "history.lua" then return Unify.mergeHistory end
    if rel == "settings/collection.lua" then return Unify.mergeCollections end
    if rel == "settings.reader.lua" or rel == "defaults.custom.lua" or rel:match("^settings/[^/]+%.lua$") then
        return Unify.mergeKeys
    end
end

local function mergeSource(fs, source, target, aliases, state)
    local total, began = 0, os.time()
    local function note(kind, rel) table.insert(state[kind], rel) end

    local function mergeLua(rel, merger, src, dst)
        local add = readTable(src) or readTable(src .. ".old") -- ended while it was saved: only the copy beside it is there
        if not add then return note("failed", rel) end
        add = repoint(add, aliases, target)
        local there = mode(fs, dst) == "file"
        local base = {}
        if there then
            base = readTable(dst)
            if not base then return note("failed", rel) end -- unreadable: leave it to KOReader's own .old copy
            if state.mtimes[rel] == nil then state.mtimes[rel] = fs.attributes(dst, "modification") end
        else
            state.mtimes[rel] = fs.attributes(src, "modification")
        end
        if merger(base, add) == 0 and there then return end
        local kept = dst .. ".before-unify"
        if there and mode(fs, kept) == nil and not copyFile(fs, dst, kept) then return note("failed", rel) end
        if writeTable(dst, base) then note(there and "merged" or "copied", rel) else note("failed", rel) end
    end

    local function walk(sub)
        local copied = {}
        local list = names(fs, sub == "" and source or source .. "/" .. sub)
        if sub == "" then
            table.insert(list, "settings.reader.lua")
            table.sort(list, function(a, b)
                local x, y = FIRST[a] or LATER[a] or 9, FIRST[b] or LATER[b] or 9
                if x ~= y then return x < y end
                return a < b
            end)
            if list[2] == list[1] or not (mode(fs, source .. "/" .. list[1]) or mode(fs, source .. "/" .. list[1] .. ".old")) then
                table.remove(list, 1)
            end
        end
        for _, name in ipairs(list) do
            local rel = sub == "" and name or sub .. "/" .. name
            local src, dst = source .. "/" .. rel, target .. "/" .. rel
            local is_dir, there = mode(fs, src) == "directory", mode(fs, dst) ~= nil
            local db = name:match("^(.+)%-wal$") or name:match("^(.+)%-shm$") or name:match("^(.+)%-journal$")
            local merger = not is_dir and mergerFor(rel)
            if (sub == "" and SKIP_TOP[name]) or name:match("%.old$") or name:match("%.unifypart$")
                    or name:match("%.before%-unify$") then
                do end -- .old next to another folder's file would be read as that file's backup
            elseif is_dir then
                if name:match("%.koplugin$") or name:match("%.sdr$") or (sub == "" and WHOLE_TOP[name]) then
                    if there then
                        note("kept", rel)
                    elseif mayWait(rel) and os.time() - began > Unify.AT_TIME then
                        table.insert(state.pending, { src, dst }) -- the program's own files: a hundred folders, five minutes on an emulator
                    else
                        note(mkdirs(fs, dst:match("^(.+)/")) and copyWhole(fs, src, dst) and "copied" or "failed", rel)
                    end
                else
                    walk(rel)
                end
            elseif merger then
                if mkdirs(fs, dst:match("^(.+)/")) then mergeLua(rel, merger, src, dst) else note("failed", rel) end
            elseif there or (db and not copied[db]) then
                note("kept", rel) -- a database journal only goes along with its own database
            elseif not db and not name:match("%.sqlite3?$") and ((fs.attributes(src, "size") or 0) > Unify.BIG
                    or total + (fs.attributes(src, "size") or 0) > Unify.AT_START
                    or mayWait(rel) and os.time() - began > Unify.AT_TIME) then
                table.insert(state.pending, { src, dst })
            elseif mkdirs(fs, dst:match("^(.+)/")) and copyFile(fs, src, dst) then
                copied[name] = true
                total = total + (fs.attributes(dst, "size") or 0)
                note("copied", rel)
            else
                note("failed", rel)
            end
        end
    end
    walk("")
end

-- Entry points ------------------------------------------------------------------------------------

--- What was done in this folder so far.
function Unify.load(target)
    local s = readTable(target .. "/" .. Unify.MARKER) or {}
    for _, k in ipairs({ "sources", "mtimes", "pending", "copied", "merged", "kept", "failed" }) do
        s[k] = type(s[k]) == "table" and s[k] or {}
    end
    return s
end

--[[--
sources: folders, the most trusted first. aliases: other spellings of the storage root, { {"/sdcard", "/storage/emulated/0"} }.
Returns the state, and true when something was read.
]]
function Unify.run(target, sources, fs, aliases)
    local state, did = Unify.load(target), false
    for _, source in ipairs(sources) do
        if source ~= target and not state.sources[source] and mode(fs, source) == "directory" then
            if not mkdirs(fs, target) then return state, did end
            local from = { source }
            for _, a in ipairs(aliases or {}) do
                if startsWith(source, a[2] .. "/") then from[#from + 1] = a[1] .. source:sub(#a[2] + 1) end
            end
            mergeSource(fs, source, target, from, state)
            local own = "/settings.reader.lua"
            if (mode(fs, source .. own) or mode(fs, source .. own .. ".old")) and not readTable(target .. own) then
                return Unify.load(target), did
            end
            state.sources[source] = os.time()
            did = true
            if not writeTable(target .. "/" .. Unify.MARKER, state) then return state, did end
        end
    end
    return state, did
end

--- Copies the big files run() left. Slow: call it in the background.
function Unify.finish(target, fs)
    local state = Unify.load(target)
    if #state.pending == 0 then return 0 end
    local left, done = {}, 0
    for _, p in ipairs(state.pending) do
        local is = mode(fs, p[1])
        if is and mode(fs, p[2]) == nil then
            if mkdirs(fs, p[2]:match("^(.+)/")) and (is == "directory" and copyWhole or copyFile)(fs, p[1], p[2]) then
                done = done + 1
            else
                left[#left + 1] = p
            end
        end
    end
    state.pending = left
    writeTable(target .. "/" .. Unify.MARKER, state)
    return done
end

return Unify
