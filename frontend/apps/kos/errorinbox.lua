-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Error inbox: every error lands in one append-only file, and "give me the errors" turns everything
not yet handed over into ONE prompt for an LLM.

File: <q_root>/errors/inbox.jsonl (default q_root = /sdcard/Q). One JSON object per line:
    {"type":"error","n":7,"time":"2026-12-15 16:50:02","source":"event:onTapRow","text":"..."}
    {"type":"delivered","upto":7,"time":"..."}          -- the prompt up to error 7 was taken
    {"type":"import","name":"crash-2026-12-15.log","time":"..."} -- a shared file was read in
Nothing is ever deleted or rewritten (append-only); "delivered" is a marker line, not a removal.

Ways in:
  * ErrorInbox.add{ source=..., text=... }     -- from code (event hook, debugger, tiles)
  * files dropped into <q_root>/errors/shared/ -- by Android Share (the share receiver writes
    there) or by hand with a file manager; imported on start and on resume
  * KOReader's own crash.log                   -- its new part is imported on start

Pure Lua + io: no UI, so it can be tested on a desktop Lua.
]]

local ErrorInbox = {}

ErrorInbox.MAX_TEXT = 20000 -- characters kept from one error or one shared text file

local function qRoot() return require("apps/kos/qfractal").here() end

function ErrorInbox.dir(root) return (root or qRoot()) .. "/errors" end
function ErrorInbox.path(root) return ErrorInbox.dir(root) .. "/inbox.jsonl" end
function ErrorInbox.sharedDir(root) return ErrorInbox.dir(root) .. "/shared" end

local function mkdirs(path)
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not ok then ok, lfs = pcall(require, "lfs") end
    if not ok then os.execute('mkdir -p "' .. path .. '"'); return end
    local acc = ""
    for part in path:gmatch("[^/]+") do
        acc = acc .. "/" .. part
        if not lfs.attributes(acc, "mode") then lfs.mkdir(acc) end
    end
end

-- minimal JSON (strings, numbers, booleans) so the module has no dependency --------------------------

local function esc(s)
    local map = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
                  ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
    return '"' .. tostring(s):gsub('[%z\1-\31"\\]', function(c)
        return map[c] or ("\\u%04x"):format(c:byte())
    end) .. '"'
end

local ORDER = { "type", "n", "upto", "time", "device", "source", "name", "text" }

function ErrorInbox.encode(t)
    local parts, seen = {}, {}
    local function put(k)
        local v = t[k]
        if v == nil or seen[k] then return end
        seen[k] = true
        local vs = type(v) == "number" and tostring(v) or type(v) == "boolean" and tostring(v) or esc(v)
        parts[#parts + 1] = esc(k) .. ":" .. vs
    end
    for _, k in ipairs(ORDER) do put(k) end
    local rest = {}
    for k in pairs(t) do if not seen[k] then rest[#rest + 1] = k end end
    table.sort(rest)
    for _, k in ipairs(rest) do put(k) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function unesc(s)
    return (s:gsub("\\u(%x%x%x%x)", function(h)
        local n = tonumber(h, 16)
        if n < 128 then return string.char(n) end
        if n < 2048 then return string.char(192 + math.floor(n / 64), 128 + n % 64) end
        return string.char(224 + math.floor(n / 4096), 128 + math.floor(n / 64) % 64, 128 + n % 64)
    end):gsub('\\(.)', { n = "\n", r = "\r", t = "\t", b = "\b", f = "\f", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }))
end

--- Decodes one line written by encode (flat object of strings/numbers/booleans).
function ErrorInbox.decode(line)
    if type(line) ~= "string" or not line:match("^%s*{") then return nil end
    local t, pos = {}, line:find("{", 1, true) + 1
    while true do
        local ks, ke, key = line:find('^%s*"(.-[^\\])"%s*:%s*', pos)
        if not ks then ks, ke, key = line:find('^%s*""%s*:%s*', pos); key = key or "" end
        if not ks then break end
        pos = ke + 1
        local c = line:sub(pos, pos)
        if c == '"' then
            local i = pos + 1
            local buf = {}
            while i <= #line do
                local ch = line:sub(i, i)
                if ch == "\\" then buf[#buf + 1] = line:sub(i, i + 1); i = i + 2
                elseif ch == '"' then break
                else buf[#buf + 1] = ch; i = i + 1 end
            end
            t[unesc(key)] = unesc(table.concat(buf))
            pos = i + 1
        else
            local _, e2, raw = line:find("^([^,}]+)", pos)
            if not raw then break end
            raw = raw:gsub("%s+$", "")
            if raw == "true" then t[key] = true elseif raw == "false" then t[key] = false
            else t[key] = tonumber(raw) or raw end
            pos = e2 + 1
        end
        local _, e3 = line:find("^%s*,", pos)
        if e3 then pos = e3 + 1 else break end
    end
    return t
end

-- reading and writing --------------------------------------------------------------------------------

--- All lines of the inbox, decoded, in order.
function ErrorInbox.read(root)
    local out = {}
    local f = io.open(ErrorInbox.path(root), "r")
    if not f then return out end
    for line in f:lines() do
        local t = ErrorInbox.decode(line)
        if t then out[#out + 1] = t end
    end
    f:close()
    return out
end

local function append(root, obj)
    mkdirs(ErrorInbox.dir(root))
    local f, err = io.open(ErrorInbox.path(root), "a")
    if not f then return false, err end
    f:write(ErrorInbox.encode(obj), "\n")
    f:close()
    return true
end

local function now() return os.date("%Y-%m-%d %H:%M:%S") end

local function lastNumber(entries)
    local n = 0
    for _, e in ipairs(entries) do
        if e.type == "error" and tonumber(e.n) and e.n > n then n = e.n end
    end
    return n
end

--- Adds one error. Returns its number.
function ErrorInbox.add(e, root)
    e = e or {}
    local text = tostring(e.text or "")
    if #text > ErrorInbox.MAX_TEXT then
        text = text:sub(1, ErrorInbox.MAX_TEXT) .. "\n[… cut, " .. #text .. " characters in total]"
    end
    local n = lastNumber(ErrorInbox.read(root)) + 1
    append(root, {
        type = "error", n = n, time = e.time or now(), device = e.device,
        source = e.source or "unknown", name = e.name, text = text,
    })
    return n
end

--- Highest error number already handed over.
function ErrorInbox.deliveredUpTo(entries)
    local upto = 0
    for _, e in ipairs(entries) do
        if e.type == "delivered" and tonumber(e.upto) and e.upto > upto then upto = e.upto end
    end
    return upto
end

--- Errors not handed over yet.
function ErrorInbox.pending(root)
    local entries = ErrorInbox.read(root)
    local upto = ErrorInbox.deliveredUpTo(entries)
    local out = {}
    for _, e in ipairs(entries) do
        if e.type == "error" and (tonumber(e.n) or 0) > upto then out[#out + 1] = e end
    end
    return out
end

function ErrorInbox.markDelivered(upto, root)
    return append(root, { type = "delivered", upto = upto, time = now() })
end

--- One prompt with every pending error. Identical errors (same source and text) are written once
-- with how many times and when they happened.
function ErrorInbox.prompt(pending, context)
    if #pending == 0 then return nil end
    local groups, order = {}, {}
    for _, e in ipairs(pending) do
        local k = (e.source or "") .. "\0" .. (e.text or "")
        if not groups[k] then groups[k] = { first = e, times = {} }; order[#order + 1] = k end
        table.insert(groups[k].times, e.time or "?")
    end
    local lines = {
        "These are errors collected by UniOS (built on KOReader; code in apps/kos), oldest first.",
        "For each one: find the cause in the code (repo TheMasihZn/koreader), fix it, and say which commit fixes it.",
        "If an error is not enough to find the cause, say exactly what extra information you need.",
    }
    if context and context ~= "" then lines[#lines + 1] = "Context: " .. context end
    lines[#lines + 1] = ("Errors: %d (%d distinct), numbers %d to %d."):format(
        #pending, #order, pending[1].n or 0, pending[#pending].n or 0)
    for i, k in ipairs(order) do
        local g = groups[k]
        local e = g.first
        lines[#lines + 1] = ""
        lines[#lines + 1] = ("### %d. #%s  %s"):format(i, tostring(e.n), e.source or "unknown")
        local when = #g.times == 1 and g.times[1]
            or ("%d times: %s … %s"):format(#g.times, g.times[1], g.times[#g.times])
        lines[#lines + 1] = "when: " .. when .. (e.device and ("  device: " .. e.device) or "")
        if e.name then lines[#lines + 1] = "file: " .. e.name end
        lines[#lines + 1] = "```"
        lines[#lines + 1] = e.text or ""
        lines[#lines + 1] = "```"
    end
    return table.concat(lines, "\n")
end

-- shared files and crash.log ---------------------------------------------------------------------

local TEXT_EXT = { txt = true, log = true, md = true, json = true, jsonl = true, lua = true, csv = true, xml = true }

--- Reads in files dropped into errors/shared/ that were not read before. `list` gives the file names
-- (tests); default lists the folder with lfs. Returns how many were imported.
function ErrorInbox.importShared(root, list)
    local dir = ErrorInbox.sharedDir(root)
    mkdirs(dir)
    local done = {}
    for _, e in ipairs(ErrorInbox.read(root)) do
        if e.type == "import" and e.name then done[e.name] = true end
    end
    local names = list
    if not names then
        names = {}
        local ok, lfs = pcall(require, "libs/libkoreader-lfs")
        if not ok then ok, lfs = pcall(require, "lfs") end
        if ok then
            for name in lfs.dir(dir) do
                if name ~= "." and name ~= ".." and lfs.attributes(dir .. "/" .. name, "mode") == "file" then
                    names[#names + 1] = name
                end
            end
        end
        table.sort(names)
    end
    local count = 0
    for _, name in ipairs(names) do
        if not done[name] then
            local ext = (name:match("%.([%w]+)$") or ""):lower()
            local text
            if TEXT_EXT[ext] then
                local f = io.open(dir .. "/" .. name, "r")
                if f then text = f:read("*a"); f:close() end
            end
            ErrorInbox.add({
                source = "shared", name = name,
                text = text or ("(file kept as is: " .. dir .. "/" .. name .. ")"),
            }, root)
            append(root, { type = "import", name = name, time = now() })
            count = count + 1
        end
    end
    return count
end

--- Imports what KOReader wrote to crash.log since the last import. `state` holds { size = n } from the
-- previous call and is updated. Returns the number of the new error, or nil.
function ErrorInbox.importCrashLog(path, state, root)
    local f = io.open(path, "r")
    if not f then return nil end
    local size = f:seek("end")
    local from = (state.size and state.size <= size) and state.size or 0
    if size == from then f:close(); return nil end
    f:seek("set", from)
    local text = f:read("*a") or ""
    f:close()
    state.size = size
    -- keep the end: the last error is at the bottom
    if #text > ErrorInbox.MAX_TEXT then text = "[…]\n" .. text:sub(-ErrorInbox.MAX_TEXT) end
    if not text:match("%S") then return nil end
    return ErrorInbox.add({ source = "crash.log", name = path, text = text }, root)
end

return ErrorInbox
