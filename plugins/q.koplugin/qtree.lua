--[[--
Q tree core: one folder `Q/` at the root of accessible storage on every device,
kept identical across devices. Pure Lua (5.1-5.4, LuaJIT); the file system and the
hash function are passed in, so the same code runs in KOReader, Termux or a test.

Model (see doc/corridor/ARCHITECTURE.md):
  * Q is the one shared space. A transport (rclone bisync to Google Drive today)
    moves bytes; this module only *observes* and *proves* sameness.
  * Each instance publishes what it holds as a manifest:
        Q/.q/sessions/<instanceId>/manifest.tsv   md5 \t size \t mtime \t path
        Q/.q/sessions/<instanceId>/presence.json  who, when, version
  * Reading every instance's manifest gives the entanglement state of each path:
        entangled  same md5 on every instance
        diverged   present everywhere, different content somewhere
        partial    missing on some instance (in flight or not yet synced)
  * Nothing is ever deleted by Q itself (append-only principle).
]]

local QTree = {}

QTree.META_DIR = ".q"

--- Suffix of files a transport is still writing (the Q Android app's LAN sync uses it).
QTree.PARTIAL_SUFFIX = ".qpart"

--- True for paths that belong to Q's own metadata (never part of a manifest).
function QTree.isMeta(rel)
    return rel == QTree.META_DIR or rel:sub(1, #QTree.META_DIR + 1) == QTree.META_DIR .. "/"
end

--- True for half-written files (never part of a manifest until complete).
function QTree.isPartial(rel)
    return rel:sub(-#QTree.PARTIAL_SUFFIX) == QTree.PARTIAL_SUFFIX
end

--- True for KOReader .sdr sidecar directories and any file inside them (hidden from Q views/manifests).
function QTree.isSdr(rel)
    local low = rel:lower()
    return low:match("%.sdr$") ~= nil or low:match("%.sdr/") ~= nil
end

--[[--
Scans `root` and returns manifest { [rel] = { md5, size, mtime } }.
fs.walk(root, cb) must call cb(rel, size, mtime) for every regular file (rel uses "/").
fs.md5(abs) returns the hex md5 of a file.
cache (optional, mutated): { [rel] = { size, mtime, md5 } }; reused when size and
mtime did not change, so a rescan costs one stat per file, not one read.
Returns manifest, stats { files, hashed, bytes }.
]]
function QTree.scan(fs, root, cache)
    cache = cache or {}
    local manifest, stats = {}, { files = 0, hashed = 0, bytes = 0 }
    local seen = {}
    fs.walk(root, function(rel, size, mtime)
        if QTree.isMeta(rel) or QTree.isPartial(rel) or QTree.isSdr(rel) then return end
        local c = cache[rel]
        local md5
        if c and c.size == size and c.mtime == mtime then
            md5 = c.md5
        else
            md5 = fs.md5(root .. "/" .. rel)
            if not md5 then return end -- unreadable: leave it out rather than guess
            cache[rel] = { size = size, mtime = mtime, md5 = md5 }
            stats.hashed = stats.hashed + 1
        end
        manifest[rel] = { md5 = md5, size = size, mtime = mtime }
        seen[rel] = true
        stats.files = stats.files + 1
        stats.bytes = stats.bytes + size
    end)
    for rel in pairs(cache) do
        if not seen[rel] then cache[rel] = nil end
    end
    return manifest, stats
end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

--- Manifest -> TSV text (sorted by path, so equal trees give byte-equal files).
function QTree.serialize(manifest)
    local lines = { "# md5\tsize\tmtime\tpath" }
    for _, rel in ipairs(sortedKeys(manifest)) do
        local e = manifest[rel]
        lines[#lines + 1] = ("%s\t%d\t%d\t%s"):format(e.md5, e.size, e.mtime, rel)
    end
    return table.concat(lines, "\n") .. "\n"
end

--- TSV text -> manifest. Unknown or broken lines are skipped.
function QTree.parse(text)
    local manifest = {}
    for line in (text or ""):gmatch("[^\n]+") do
        if line:sub(1, 1) ~= "#" then
            local md5, size, mtime, rel = line:match("^(%x+)\t(%d+)\t(%-?%d+)\t(.+)$")
            if md5 then
                manifest[rel] = { md5 = md5, size = tonumber(size), mtime = tonumber(mtime) }
            end
        end
    end
    return manifest
end

--- md5 of the serialized manifest = one fingerprint of a whole tree.
function QTree.fingerprint(manifest, md5string)
    return md5string(QTree.serialize(manifest))
end

--[[--
Compares the manifests of all instances: manifests = { [instanceId] = manifest }.
Returns {
  instances = { sorted ids },
  entangled = { rel... }, diverged = { rel... }, partial = { rel... },
  detail = { [rel] = { [instanceId] = md5 or false } },
  ratio = #entangled / #all paths (1 when there are no files),
}
]]
function QTree.entangle(manifests)
    local ids = sortedKeys(manifests)
    local all = {}
    for _, id in ipairs(ids) do
        for rel in pairs(manifests[id]) do all[rel] = true end
    end
    local state = { instances = ids, entangled = {}, diverged = {}, partial = {}, detail = {} }
    local paths = sortedKeys(all)
    for _, rel in ipairs(paths) do
        local detail, first, same, everywhere = {}, nil, true, true
        for _, id in ipairs(ids) do
            local e = manifests[id][rel]
            detail[id] = e and e.md5 or false
            if not e then
                everywhere = false
            elseif first == nil then
                first = e.md5
            elseif e.md5 ~= first then
                same = false
            end
        end
        state.detail[rel] = detail
        if not everywhere then
            table.insert(state.partial, rel)
        elseif same then
            table.insert(state.entangled, rel)
        else
            table.insert(state.diverged, rel)
        end
    end
    state.ratio = (#paths == 0) and 1 or (#state.entangled / #paths)
    return state
end

--- Human readable entanglement report.
function QTree.report(state, maxLines)
    maxLines = maxLines or 40
    local out = {}
    local function p(s) out[#out + 1] = s end
    p(("instances: %d (%s)"):format(#state.instances, table.concat(state.instances, ", ")))
    local total = #state.entangled + #state.diverged + #state.partial
    p(("paths: %d   entangled: %d   diverged: %d   partial: %d"):format(
        total, #state.entangled, #state.diverged, #state.partial))
    p(("entanglement: %.1f %%"):format(100 * state.ratio))
    local function list(title, rels, showWho)
        if #rels == 0 then return end
        p("")
        p(title)
        for i, rel in ipairs(rels) do
            if i > maxLines then p(("  … %d more"):format(#rels - maxLines)); break end
            local line = "  " .. rel
            if showWho then
                local have, miss = {}, {}
                for _, id in ipairs(state.instances) do
                    local md5 = state.detail[rel][id]
                    if md5 then have[#have + 1] = id .. ":" .. md5:sub(1, 6) else miss[#miss + 1] = id end
                end
                line = line .. "  [" .. table.concat(have, " ") .. "]"
                if #miss > 0 then line = line .. "  missing on " .. table.concat(miss, ", ") end
            end
            p(line)
        end
    end
    list("diverged (same path, different content):", state.diverged, true)
    list("partial (not on every instance yet):", state.partial, true)
    return table.concat(out, "\n")
end

local function jsonString(s)
    s = tostring(s):gsub('[%c"\\]', function(c)
        local map = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
        return map[c] or ("\\u%04x"):format(c:byte())
    end)
    return '"' .. s .. '"'
end

--- presence.json content (flat object of strings and numbers, keys sorted).
function QTree.presence(fields)
    local parts = {}
    for _, k in ipairs(sortedKeys(fields)) do
        local v = fields[k]
        parts[#parts + 1] = jsonString(k) .. ": " .. (type(v) == "number" and tostring(v) or jsonString(v))
    end
    return "{\n  " .. table.concat(parts, ",\n  ") .. "\n}\n"
end

--- Safe instance id: letters, digits, dot, dash, underscore.
function QTree.instanceId(device, app)
    local id = (tostring(device or "device") .. "-" .. tostring(app or "app")):gsub("[^%w%.%-_]", "_")
    return id
end

return QTree
