-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Chronicle: what ALM was asked, what was being said at that moment, and which way it fell.

Append-only. One JSON object per line in <Q>/alm/<device>.chronicle.jsonl (one file per device, so two
devices never write the same file). Nothing is ever edited; a note is a new line about an earlier answer.

    {"ts":…,"kind":"ask","by":"alm"|"model","q":…,"heard":…,"heard_from":…,"heard_to":…,
     "index":…,"value":…,"answer":…,"why":…,"files":[…]}
    {"ts":…,"kind":"note","index":…,"note":…}

`heard` is the delta of the always-on speech store (<Q>/voice/transcript.jsonl): what was said since the
line before it in the chronicle. The full record stays there; heard_from/heard_to say which part this is.

Pure Lua (lfs is passed in), tested by tools/corridor/alm_test.lua.
]]

local Chronicle = {}

Chronicle.HEARD_BYTES = 32 * 1024  -- at most this much of the end of the transcript goes into one line
Chronicle.TAIL_BYTES = 256 * 1024  -- how much of the chronicle is read to find the last lines
Chronicle.FIRST_SECONDS = 600      -- the first line of a chronicle takes the last ten minutes

local FIELDS = { "ts", "kind", "by", "q", "heard", "heard_from", "heard_to", "index", "value", "answer", "why", "note" }

local ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function quote(s)
    return '"' .. tostring(s):gsub('[%z\1-\31"\\]', function(c)
        return ESCAPES[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

--- One line, fields always in the same order.
function Chronicle.encode(entry)
    local out = {}
    for _, k in ipairs(FIELDS) do
        local v = entry[k]
        if v ~= nil then out[#out + 1] = quote(k) .. ":" .. (type(v) == "number" and tostring(v) or quote(v)) end
    end
    if entry.files and entry.files[1] then
        local files = {}
        for i, p in ipairs(entry.files) do files[i] = quote(p) end
        out[#out + 1] = '"files":[' .. table.concat(files, ",") .. "]"
    end
    return "{" .. table.concat(out, ",") .. "}"
end

--- The plain fields of a JSON line (strings and numbers), or nil.
local function decode(line)
    local node = require("apps/kos/jsonpretty").parse(line)
    if not (node and node.kind == "object") then return nil end
    local out = {}
    for _, e in ipairs(node.entries) do
        if e.value and (e.value.kind == "string" or e.value.kind == "number") then out[e.key] = e.value.value end
    end
    return out
end

--- Whole lines from the last `bytes` of a file, oldest first.
local function tail(path, bytes)
    local f = io.open(path, "rb")
    if not f then return {} end
    local size = f:seek("end") or 0
    local from = math.max(0, size - bytes)
    f:seek("set", from)
    local text = f:read("*a") or ""
    f:close()
    if from > 0 then text = text:gsub("^[^\n]*\n?", "", 1) end -- it starts inside a line
    local lines = {}
    for line in text:gmatch("[^\r\n]+") do lines[#lines + 1] = line end
    return lines
end

function Chronicle.now(seconds) return os.date("!%Y-%m-%dT%H:%M:%SZ", seconds) end

--- Times come with and without milliseconds; this makes them sort as text.
local function key(ts)
    ts = tostring(ts or ""):gsub("Z$", "")
    return ts:find(".", 1, true) and ts or ts .. ".000"
end

function Chronicle.path(q_root, device)
    device = tostring(device or ""):gsub("[^%w_%-]", "_")
    return q_root .. "/alm/" .. (device ~= "" and device or "device") .. ".chronicle.jsonl"
end

--- Adds one line. Returns true, or nil and why it was not written.
function Chronicle.append(path, entry, makePath)
    if makePath then makePath((path:gsub("/[^/]*$", ""))) end
    local f, err = io.open(path, "ab")
    if not f then return nil, err end
    entry.ts = entry.ts or Chronicle.now()
    local ok, werr = f:write(Chronicle.encode(entry) .. "\n")
    local closed, cerr = f:close()
    if ok and closed then return true end
    return nil, werr or cerr
end

--- Puts the lines that had to wait at the end of the chronicle. Returns true, or nil and why they still wait.
function Chronicle.flush(path, waiting, makePath)
    local f = io.open(waiting, "rb")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    if text == "" then return true end
    if makePath then makePath((path:gsub("/[^/]*$", ""))) end
    local out, err = io.open(path, "ab")
    if not out then return nil, err end
    local ok, werr = out:write(text)
    local closed, cerr = out:close()
    if not (ok and closed) then return nil, werr or cerr end
    os.remove(waiting) -- only now: a line may come twice after a crash, but is never lost
    return true
end

--[[-- Adds one line; while the chronicle can't be written it goes into `waiting`, a file of the program's own settings, and from there
into the chronicle as soon as that can be written. Returns true, or nil, why, and whether the line is kept. ]]
function Chronicle.keep(path, waiting, entry, makePath)
    entry.ts = entry.ts or Chronicle.now()
    local ok, err = Chronicle.flush(path, waiting, makePath)
    if ok then ok, err = Chronicle.append(path, entry, makePath) end
    if ok then return true end
    return nil, err, Chronicle.append(waiting, entry, makePath) == true
end

--- The last lines, oldest first; those that wait (see keep) are the newest.
function Chronicle.read(path, waiting)
    local out = {}
    for _, file in ipairs{ path, waiting } do
        for _, line in ipairs(tail(file, Chronicle.TAIL_BYTES)) do out[#out + 1] = decode(line) end
    end
    return out
end

--- What was said after the last line of the chronicle: { text, from, to }, or nil when nothing was.
function Chronicle.heard(q_root, path, now, waiting)
    local since
    for _, e in ipairs(Chronicle.read(path, waiting)) do
        if e.heard_to then since = key(e.heard_to) end
    end
    since = since or key(Chronicle.now((now or os.time()) - Chronicle.FIRST_SECONDS))
    local texts, from, to = {}, nil, nil
    for _, line in ipairs(tail(q_root .. "/voice/transcript.jsonl", Chronicle.HEARD_BYTES)) do
        local e = decode(line)
        if e and e.ts and e.text and e.text ~= "" and key(e.ts) > since then
            texts[#texts + 1] = e.text
            from, to = from or e.ts, e.ts
        end
    end
    if #texts == 0 then return nil end
    return { text = table.concat(texts, "\n"), from = from, to = to }
end

-- Written all the time, so never "new": the speech store, subtitles, error log and ALM's own folder.
local SKIP = { voice = true, srt = true, errors = true, alm = true, notifications = true }

--- Files under `root` changed after `since` (seconds), newest first: { { path, time } }.
-- Looks at the upper folders first and stops after `limit` entries, so a big Q can't hold up the screen.
function Chronicle.newFiles(root, since, lfs, limit)
    local found, queue, seen = {}, { { root, 1 } }, 0
    limit = limit or 1500
    while queue[1] and seen < limit do
        local dir, depth = queue[1][1], queue[1][2]
        table.remove(queue, 1)
        local ok, iter, state = pcall(lfs.dir, dir)
        if ok then
            for name in iter, state do
                if name:sub(1, 1) ~= "." and not name:match("%.sdr$") and not (depth == 1 and SKIP[name]) then
                    seen = seen + 1
                    local path = dir .. "/" .. name
                    local a = lfs.attributes(path)
                    if a and a.mode == "directory" then
                        if depth < 4 then queue[#queue + 1] = { path, depth + 1 } end
                    elseif a and a.mode == "file" and a.modification > since then
                        found[#found + 1] = { path = path, time = a.modification }
                    end
                    if seen >= limit then break end
                end
            end
        end
    end
    table.sort(found, function(a, b)
        if a.time ~= b.time then return a.time > b.time end
        return a.path < b.path
    end)
    return found
end

return Chronicle
