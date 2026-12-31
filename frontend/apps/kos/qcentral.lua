-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Q central: every device's Q goes into one central Q on Google Drive, one master shapes it.
Pure Lua (5.1-5.5, LuaJIT); file system and hash are passed in. Spec: doc/qFractal.md.

  * Central Q: the Q folder in the Drive of the main account (the heart of the OS). Its
    Drive folder id is kept on each device in Q/.q/central.conf (root_folder_id=...), never
    in this public repository. q-sync.sh then syncs against that folder.
  * Every device only adds (rclone copy, never delete). Only the master changes the shape:
    seals levels, writes integrals, dedups. Q/.q/master.json names the master instance.
  * Dedup: files are cut into content-defined chunks (a rolling hash picks the cut points, so
    an insert early in a file does not shift every later chunk). A chunk is stored once in
    Q/.q/chunks/<h2>/<hash>; a file becomes a recipe, Q/.q/recipes/<rel>.tsv, the list of its
    chunks. Chunks shared by several files are the overlaps the master (a language model)
    looks at to merge information and to decide where a new Q level fits.
  * Shift: when the master opens a new level, it appends one line to Q/.q/shift.jsonl.
    Every model that connects to Q reads the last line first: that is the current root.
]]

local QCentral = {}

QCentral.MASTER = ".q/master.json"
QCentral.SHIFT = ".q/shift.jsonl"
QCentral.CONF = ".q/central.conf"
QCentral.CHUNKS = ".q/chunks"
QCentral.RECIPES = ".q/recipes"

-- chunk sizes in bytes: cut points average ~AVG, never below MIN or above MAX
QCentral.MIN, QCentral.AVG, QCentral.MAX = 1024, 4096, 16384
local WINDOW, BASE, MOD = 48, 257, 2147483647

local function join(a, b) return (a:sub(-1) == "/") and (a .. b) or (a .. "/" .. b) end

local function jsonStr(s)
    return '"' .. tostring(s):gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
        return ("\\u%04x"):format(c:byte())
    end) .. '"'
end

--[[--
Content-defined cut points of `data`. Returns a list of { offset (1-based), length }.
Same bytes give the same chunks wherever they sit in a file.
]]
function QCentral.chunk(data, min, avg, max)
    min, avg, max = min or QCentral.MIN, avg or QCentral.AVG, max or QCentral.MAX
    local out, n = {}, #data
    local pow = 1
    for _ = 1, WINDOW - 1 do pow = (pow * BASE) % MOD end
    local start = 1
    while start <= n do
        local h, len, cut = 0, 0, nil
        local i = start
        while i <= n do
            len = i - start + 1
            local b = data:byte(i)
            if len > WINDOW then
                local old = data:byte(i - WINDOW)
                h = (h - (old * pow) % MOD + MOD) % MOD
            end
            h = (h * BASE + b) % MOD
            if (len >= min and h % avg == avg - 1) or len >= max then cut = len; break end
            i = i + 1
        end
        cut = cut or (n - start + 1)
        out[#out + 1] = { start, cut }
        start = start + cut
    end
    return out
end

--[[--
Stores `data` (the bytes of Q-relative path `rel`) as chunks + recipe under `root`.
hash(s) returns a hex id (md5 in KOReader). Returns recipe (list of hashes), new (count of
chunks that were not stored before), size.
]]
function QCentral.store(fs, root, rel, data, hash)
    local recipe, new = {}, 0
    for _, c in ipairs(QCentral.chunk(data)) do
        local piece = data:sub(c[1], c[1] + c[2] - 1)
        local h = hash(piece)
        local dir = join(join(root, QCentral.CHUNKS), h:sub(1, 2))
        local p = join(dir, h)
        if fs.kind(p) ~= "file" then
            fs.mkdir(dir)
            fs.write(p, piece)
            new = new + 1
        end
        recipe[#recipe + 1] = h .. "\t" .. c[2]
    end
    local rp = join(join(root, QCentral.RECIPES), rel .. ".tsv")
    fs.mkdir(rp:match("^(.*)/[^/]*$"))
    fs.write(rp, table.concat(recipe, "\n") .. "\n")
    return recipe, new, #data
end

--- Rebuilds a file from its recipe (proves nothing was lost by dedup).
function QCentral.restore(fs, root, rel)
    local r = fs.read(join(join(root, QCentral.RECIPES), rel .. ".tsv"))
    if not r then return nil end
    local parts = {}
    for h in r:gmatch("([%x]+)\t%d+") do
        local piece = fs.read(join(join(join(root, QCentral.CHUNKS), h:sub(1, 2)), h))
        if not piece then return nil, "missing chunk " .. h end
        parts[#parts + 1] = piece
    end
    return table.concat(parts)
end

--[[--
Overlaps across recipes: { { hash, bytes, files = { rel, ... } } ... } for every chunk used
by more than one file, biggest first, plus totals { logical, stored, saved }.
recipes: { [rel] = recipe } as returned by store.
]]
function QCentral.overlaps(recipes)
    local users, size, logical = {}, {}, 0
    for rel, recipe in pairs(recipes) do
        local seen = {}
        for _, line in ipairs(recipe) do
            local h, n = line:match("^(%x+)\t(%d+)$")
            n = tonumber(n); logical = logical + n; size[h] = n
            if not seen[h] then
                seen[h] = true
                users[h] = users[h] or {}
                table.insert(users[h], rel)
            end
        end
    end
    local out, stored = {}, 0
    for h, files in pairs(users) do
        stored = stored + size[h]
        if #files > 1 then
            table.sort(files)
            out[#out + 1] = { hash = h, bytes = size[h], files = files }
        end
    end
    table.sort(out, function(a, b)
        if a.bytes * #a.files ~= b.bytes * #b.files then return a.bytes * #a.files > b.bytes * #b.files end
        return a.hash < b.hash
    end)
    return out, { logical = logical, stored = stored, saved = logical - stored }
end

--[[--
Overlaps between temporal neighbours first: keeps the overlaps whose files sit at most `gap`
levels apart (phiOf(rel) gives a file's level), nearest first. These are deduplicated first,
because what sits close in φ was made close together.
]]
function QCentral.adjacent(overlaps, phiOf, gap)
    gap = gap or 1
    local out = {}
    for _, o in ipairs(overlaps) do
        local lo, hi
        for _, rel in ipairs(o.files) do
            local p = phiOf(rel)
            lo = (lo == nil or p < lo) and p or lo
            hi = (hi == nil or p > hi) and p or hi
        end
        if hi - lo <= gap then o.spread = hi - lo; out[#out + 1] = o end
    end
    table.sort(out, function(a, b)
        if a.spread ~= b.spread then return a.spread < b.spread end
        return a.bytes * #a.files > b.bytes * #b.files
    end)
    return out
end

--[[--
Cleanup plan for an offline device: which local files could go because the full snapshot
keeps them. Changes nothing; the caller writes the plan for a person to read.
local: { [rel] = { md5, size } } (this device's manifest)
kept: function(md5, rel) -> true when the online node holds those bytes
opts: { pinned = { [rel] = true }, used = { [rel] = true } (files the device depends on now),
        phiOf = function(rel) -> level }
Only files in older levels (φ ≥ 1) are proposed; φ0, .q, pinned and used files stay.
Returns list { rel, size, phi } (biggest first), bytes.
]]
function QCentral.evictPlan(localManifest, kept, opts)
    opts = opts or {}
    local phiOf = opts.phiOf or function(rel)
        local phi = 0
        for seg in rel:gmatch("[^/]+") do if seg == "Q" then phi = phi + 1 else break end end
        return phi
    end
    local out, bytes = {}, 0
    for rel, e in pairs(localManifest) do
        local phi = phiOf(rel)
        local meta = rel == ".q" or rel:sub(1, 3) == ".q/"
        if phi >= 1 and not meta and not (opts.pinned and opts.pinned[rel]) and not (opts.used and opts.used[rel])
            and e.md5 and kept(e.md5, rel) then
            out[#out + 1] = { rel = rel, size = e.size or 0, phi = phi }
            bytes = bytes + (e.size or 0)
        end
    end
    table.sort(out, function(a, b) if a.size ~= b.size then return a.size > b.size end return a.rel < b.rel end)
    return out, bytes
end

--- Instance id of the master, or nil.
function QCentral.master(fs, root)
    local s = fs.read(join(root, QCentral.MASTER))
    return s and s:match('"instance"%s*:%s*"([^"]*)"')
end

function QCentral.isMaster(fs, root, instanceId)
    return QCentral.master(fs, root) == instanceId
end

--- Makes `instanceId` the master if there is none yet. Returns the master after the call.
function QCentral.claimMaster(fs, root, instanceId, clock)
    local m = QCentral.master(fs, root)
    if m then return m end
    fs.mkdir(join(root, ".q"))
    fs.write(join(root, QCentral.MASTER),
        ('{"instance":%s,"since":%s}\n'):format(jsonStr(instanceId), jsonStr(clock or "")))
    return instanceId
end

--- Appends a shift: the active level is now φ at path (relative to Q). Only the master may.
function QCentral.signalShift(fs, root, instanceId, phi, rel, clock, note)
    if not QCentral.isMaster(fs, root, instanceId) then return false, "only the master shifts Q" end
    fs.mkdir(join(root, ".q"))
    fs.append(join(root, QCentral.SHIFT), ('{"phi":%d,"active":%s,"clock":%s,"by":%s,"note":%s}\n'):format(
        phi, jsonStr(rel), jsonStr(clock or ""), jsonStr(instanceId), jsonStr(note or "")))
    return true
end

--- The last shift { phi, active } (what a connecting model reads first), or nil.
function QCentral.currentShift(fs, root)
    local s = fs.read(join(root, QCentral.SHIFT))
    if not s then return nil end
    local last
    for line in s:gmatch("[^\n]+") do last = line end
    if not last then return nil end
    return { phi = tonumber(last:match('"phi":(%d+)')), active = last:match('"active":"([^"]*)"') }
end

--- Reads Q/.q/central.conf (key=value lines). Returns a table.
function QCentral.conf(fs, root)
    local out = {}
    local s = fs.read(join(root, QCentral.CONF)) or ""
    for k, v in s:gmatch("([%w_]+)%s*=%s*([^\n]*)") do out[k] = v:gsub("%s+$", "") end
    return out
end

return QCentral
