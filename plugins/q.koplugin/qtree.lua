-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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
QTree.LEDGER_REL = ".q/ledger.tsv"
QTree.UPDATES_REL = ".q/updates"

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

--- Files that hold secrets (API keys, tokens, private keys) never leave the device: not scanned,
--- not in the ledger, excluded from every rclone copy. Same list as QSecrets.kt in the Q app.
local SECRET_EXT = { key = true, token = true, secret = true, pem = true, p12 = true, pfx = true, jks = true, keystore = true }
local SECRET_NAMES = { [".env"] = true, ["credentials.json"] = true, ["google.json"] = true }
local SECRET_PREFIXES = { "client_secret", "id_rsa", "id_ed25519", "id_ecdsa", ".env." }

function QTree.isSecret(rel)
    local low = rel:lower():gsub("\\", "/")
    local dir, name = low:match("^(.*)/([^/]*)$")
    if not name then dir, name = "", low end
    if ("/" .. dir .. "/"):find("/%.?secrets/") then return true end
    if SECRET_NAMES[name] then return true end
    for _i, p in ipairs(SECRET_PREFIXES) do
        if name:sub(1, #p) == p then return true end
    end
    local ext = name:match("%.([^.]+)$")
    return ext ~= nil and SECRET_EXT[ext] == true
end

--- rclone filter flags for the secret list (patterns are matched case-insensitively).
QTree.SECRET_EXCLUDES = '--ignore-case --exclude "*.key" --exclude "*.token" --exclude "*.secret"'
    .. ' --exclude "*.pem" --exclude "*.p12" --exclude "*.pfx" --exclude "*.jks" --exclude "*.keystore"'
    .. ' --exclude ".env" --exclude ".env.*" --exclude "credentials.json" --exclude "google.json" --exclude "client_secret*"'
    .. ' --exclude "id_rsa*" --exclude "id_ed25519*" --exclude "id_ecdsa*"'
    .. ' --exclude "secrets/**" --exclude ".secrets/**"'

--- True for ephemeral per-device app runtime caches under `Q/apps/<app>/{cache,ota,clipboard}`.
--- KOReader's own folder inside Q (Q/koreader, since 2026-12-22) holds this device's settings, cache,
-- history and logs: they never travel as files (settings go key by key through Q/.q/settings).
QTree.DEVICE_LOCAL = { "settings.reader.lua", "settings", "cache", "history", "history.lua", "docsettings",
    "ota", "clipboard", "crash.log", "crash.prev.log", "unified.lua", "corridors", "source" }

function QTree.isDeviceLocal(rel)
    local low = rel:lower()
    local rest = low:match("^koreader/(.+)$")
    if not rest then return false end
    for _, name in ipairs(QTree.DEVICE_LOCAL) do
        if rest == name or rest:sub(1, #name + 1) == name .. "/" or rest:match("^" .. name:gsub("%.", "%%.") .. "%.") then
            return true
        end
    end
    return false
end

function QTree.isVolatileAppCache(rel)
    if QTree.isDeviceLocal(rel) then return true end
    local low = rel:lower()
    return low:match("^apps/[^/]+/cache$") ~= nil
        or low:match("^apps/[^/]+/cache/") ~= nil
        or low:match("^apps/[^/]+/ota$") ~= nil
        or low:match("^apps/[^/]+/ota/") ~= nil
        or low:match("^apps/[^/]+/clipboard$") ~= nil
        or low:match("^apps/[^/]+/clipboard/") ~= nil
end

--- Diaries that UniOS writes by itself: the log of slow frames and the master record of files. Each sync makes frames slow and
-- writes files, so both would start the next sync, for ever. They are taken once an hour, with their state of then.
QTree.DIARY_SECONDS = 3600

function QTree.isDiary(rel)
    return rel:sub(1, 12) == "logs/frames/" or rel:sub(1, 13) == "masterRecord/"
end

--[[--
Scans `root` and returns manifest { [rel] = { md5, size, mtime } }.
fs.walk(root, cb) must call cb(rel, size, mtime) for every regular file (rel uses "/").
fs.md5(abs) returns the hex md5 of a file.
cache (optional, mutated): { [rel] = { size, mtime, md5 } }; reused when size and
mtime did not change, so a rescan costs one stat per file, not one read.
now (optional, seconds): a diary that changed within the hour is listed as it was.
Returns manifest, stats { files, hashed, bytes }.
]]
function QTree.scan(fs, root, cache, now)
    cache = cache or {}
    local manifest, stats = {}, { files = 0, hashed = 0, bytes = 0 }
    local seen = {}
    fs.walk(root, function(rel, size, mtime)
        if QTree.isMeta(rel) or QTree.isPartial(rel) or QTree.isSdr(rel) or QTree.isVolatileAppCache(rel)
            or QTree.isSecret(rel) then return end
        local c = cache[rel]
        local md5
        if c and c.size == size and c.mtime == mtime then
            md5 = c.md5
        elseif now and c and c.at and now >= c.at and now - c.at < QTree.DIARY_SECONDS then
            md5, size, mtime = c.md5, c.size, c.mtime
        else
            md5 = fs.md5(root .. "/" .. rel)
            if not md5 then return end -- unreadable: leave it out rather than guess
            cache[rel] = { size = size, mtime = mtime, md5 = md5, at = QTree.isDiary(rel) and now or nil }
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

--- What makes two Qs "the same": every path and its content, nothing else (mtime and the
--- order files arrived in differ between devices, so they are left out). settings (optional)
--- = { [journal name] = md5 } of Q/.q/settings/*.qset, the settings and screen layout of every
--- node (frontend/apps/kos/qsettings.lua), so equal state also means equal settings.
function QTree.contentText(manifest, settings)
    local lines = {}
    for _, rel in ipairs(sortedKeys(manifest or {})) do
        lines[#lines + 1] = manifest[rel].md5 .. "\t" .. rel
    end
    for _, name in ipairs(sortedKeys(settings or {})) do
        lines[#lines + 1] = settings[name] .. "\t" .. QTree.META_DIR .. "/settings/" .. name
    end
    return table.concat(lines, "\n") .. "\n"
end

--- Hex hash of contentText: equal on two devices exactly when their Qs hold the same files
--- and the same settings journals. The Q state emoji are its first bytes (qemoji.lua).
--- Each node writes its own to Q/.q/sessions/<id>/state.txt.
function QTree.stateHash(manifest, md5string, settings)
    return md5string(QTree.contentText(manifest, settings))
end

--[[--
Are all nodes one? manifests = { [instanceId] = manifest }.
Returns { one = bool, ids = { sorted }, hash = { [id] = hex }, groups = n distinct states }.
states (optional) = { [id] = hex from that node's state.txt }. One means at least two nodes and
every node's state is the same.
]]
function QTree.oneness(manifests, md5string, states)
    local ids = sortedKeys(manifests or {})
    local hash, seen, groups = {}, {}, 0
    for _, id in ipairs(ids) do
        -- a node's own state.txt (files + settings) when it wrote one, else its files only
        hash[id] = (states and states[id]) or QTree.stateHash(manifests[id], md5string)
        if not seen[hash[id]] then seen[hash[id]] = true; groups = groups + 1 end
    end
    return { one = #ids >= 2 and groups == 1, ids = ids, hash = hash, groups = groups }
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
    -- Total node count = number of entangled devices (devices holding every known path with matching md5).
    -- A device is entangled when it has zero missing paths and agrees with the converged hash on every path.
    local entangled_ids, catching_up_ids = {}, {}
    local target_hash = {}
    for _i, rel in ipairs(paths) do
        local counts, best_md5, best_n = {}, nil, 0
        for _j, id in ipairs(ids) do
            local h = state.detail[rel][id]
            if h then
                counts[h] = (counts[h] or 0) + 1
                if counts[h] > best_n or (counts[h] == best_n and (best_md5 == nil or h < best_md5)) then
                    best_md5, best_n = h, counts[h]
                end
            end
        end
        target_hash[rel] = best_md5
    end
    for _i, id in ipairs(ids) do
        local synced = true
        for _j, rel in ipairs(paths) do
            if state.detail[rel][id] ~= target_hash[rel] then
                synced = false
                break
            end
        end
        if synced then
            entangled_ids[#entangled_ids + 1] = id
        else
            catching_up_ids[#catching_up_ids + 1] = id
        end
    end
    state.total_devices = #ids
    state.entangled_ids = entangled_ids
    state.catching_up_ids = catching_up_ids
    state.entangled_nodes = #entangled_ids
    -- By definition: the number of entangled devices IS the total node count of the Q cluster.
    state.node_count = #entangled_ids
    return state
end

--- Human readable entanglement report.
function QTree.report(state, maxLines)
    maxLines = maxLines or 40
    local out = {}
    local function p(s) out[#out + 1] = s end
    p(("nodes (entangled devices): %d / %d seen"):format(state.node_count or #state.instances, #state.instances))
    p(("instances: %d (%s)"):format(#state.instances, table.concat(state.instances, ", ")))
    if state.catching_up_ids and #state.catching_up_ids > 0 then
        p(("catching up: %s"):format(table.concat(state.catching_up_ids, ", ")))
    end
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

---------------------------------------------------------------------------
-- Append-only Delta Ledger & Auto-Generated Catch-Up Scripts (Lossless)
---------------------------------------------------------------------------

--- Lossless diff between previous and next manifests.
-- Never emits deletes (append-only principle). Returns { added = {...}, updated = {...} }.
function QTree.diff(prev_manifest, next_manifest)
    prev_manifest = prev_manifest or {}
    next_manifest = next_manifest or {}
    local added, updated = {}, {}
    for _i, rel in ipairs(sortedKeys(next_manifest)) do
        local cur = next_manifest[rel]
        local old = prev_manifest[rel]
        if not old then
            added[#added + 1] = { path = rel, md5 = cur.md5, size = cur.size, mtime = cur.mtime }
        elseif old.md5 ~= cur.md5 then
            updated[#updated + 1] = { path = rel, md5 = cur.md5, size = cur.size, mtime = cur.mtime, prev_md5 = old.md5 }
        end
    end
    return { added = added, updated = updated }
end

--- Parses Q/.q/ledger.tsv into { latest_seq, latest_fp, entries, latest_by_path }.
function QTree.parseLedger(text)
    local ledger = { latest_seq = 0, latest_fp = nil, entries = {}, latest_by_path = {} }
    for line in (text or ""):gmatch("[^\r\n]+") do
        if line ~= "" and line:sub(1, 1) ~= "#" then
            local seq, ts, inst, fp, op, hash, size, mtime, path =
                line:match("^(%d+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([AU])\t(%x+)\t(%d+)\t(%-?%d+)\t(.+)$")
            if seq then
                local n = tonumber(seq)
                local entry = {
                    seq = n,
                    ts = ts,
                    instanceId = inst,
                    fingerprint = fp,
                    op = op,
                    md5 = hash,
                    size = tonumber(size),
                    mtime = tonumber(mtime),
                    path = path,
                }
                ledger.entries[#ledger.entries + 1] = entry
                if n >= ledger.latest_seq then
                    ledger.latest_seq = n
                    ledger.latest_fp = fp
                end
                local prev = ledger.latest_by_path[path]
                if not prev or n >= prev.seq then
                    ledger.latest_by_path[path] = entry
                end
            end
        end
    end
    return ledger
end

--- Formats append-only TSV lines for a new revision `seq`.
function QTree.formatLedgerDelta(seq, ts, instance_id, fingerprint, diff, include_header)
    local lines = {}
    if include_header then
        lines[#lines + 1] = "# seq\tts\tinstanceId\tfingerprint\top\tmd5\tsize\tmtime\tpath"
    end
    local function addRows(list, op)
        for _i, e in ipairs(list or {}) do
            lines[#lines + 1] = ("%d\t%s\t%s\t%s\t%s\t%s\t%d\t%d\t%s"):format(
                seq, ts, instance_id, fingerprint, op, e.md5, e.size or 0, e.mtime or 0, e.path)
        end
    end
    addRows(diff and diff.added, "A")
    addRows(diff and diff.updated, "U")
    if #lines == 0 then return "" end
    return table.concat(lines, "\n") .. "\n"
end

--- Compares a device's local manifest and last applied seq against the shared ledger.
-- Returns { up_to_date, last_seq, latest_seq, behind_by, to_download = {...} }.
function QTree.planCatchUp(ledger, local_manifest, last_seq)
    ledger = ledger or { latest_seq = 0, latest_by_path = {} }
    local_manifest = local_manifest or {}
    last_seq = tonumber(last_seq) or 0
    local to_download = {}
    for _i, path in ipairs(sortedKeys(ledger.latest_by_path or {})) do
        local target = ledger.latest_by_path[path]
        local have = local_manifest[path]
        if not have then
            to_download[#to_download + 1] = {
                path = path, md5 = target.md5, size = target.size, seq = target.seq, reason = "missing",
            }
        elseif have.md5 ~= target.md5 then
            to_download[#to_download + 1] = {
                path = path, md5 = target.md5, size = target.size, seq = target.seq, reason = "outdated",
            }
        end
    end
    local behind_by = math.max(0, (ledger.latest_seq or 0) - last_seq)
    local up_to_date = (#to_download == 0) and (behind_by == 0)
    return {
        up_to_date = up_to_date,
        last_seq = last_seq,
        latest_seq = ledger.latest_seq or 0,
        behind_by = behind_by,
        to_download = to_download,
    }
end

--- Deterministic immutable step basename: e.g. "0001-a1b2c3d4".
function QTree.stepBaseName(seq, fingerprint)
    local fp8 = tostring(fingerprint or "00000000"):sub(1, 8)
    return string.format("%04d-%s", tonumber(seq) or 0, fp8)
end

local function collectDiffPaths(diff)
    local paths = {}
    for _i, e in ipairs((diff and diff.added) or {}) do paths[#paths + 1] = e.path end
    for _i, e in ipairs((diff and diff.updated) or {}) do paths[#paths + 1] = e.path end
    table.sort(paths)
    return paths
end

--- Immutable per-revision POSIX shell delta downloader (parallel async-safe with .qpart).
function QTree.renderUpdateStepSh(seq, ts, instance_id, fingerprint, diff)
    local paths = collectDiffPaths(diff)
    local lines = {
        "#!/usr/bin/env bash",
        string.format("# Q append-only delta step %04d (%s by %s, fp=%s)", seq, ts, instance_id, fingerprint),
        "set -euo pipefail",
        'Q="${Q:-$([ -d /storage/emulated/0 ] && echo /storage/emulated/0/Q || echo "$HOME/Q")}"',
        'Q_REMOTE="${Q_REMOTE:-gdrive:Q}"',
        'Q_STATE_DIR="${Q_STATE_DIR:-$HOME/.q-sync}"',
        'mkdir -p "$Q" "$Q_STATE_DIR"',
        string.format('STEP_SEQ=%d', seq),
        string.format('STEP_FP="%s"', fingerprint),
        'LOCAL_SEQ="$(cat "$Q_STATE_DIR/last_seq" 2>/dev/null || echo 0)"',
        'if [ "${1:-}" != "--force" ] && [ "$LOCAL_SEQ" -ge "$STEP_SEQ" ]; then exit 0; fi',
        'rclone copy "$Q_REMOTE" "$Q" \\',
        '    --files-from - \\',
        '    --transfers=6 --checkers=8 \\',
        '    --partial-suffix=.qpart \\',
        '    --exclude "*.sdr/**" --exclude "*.qpart" ' .. QTree.SECRET_EXCLUDES .. ' <<\'__Q_FILES__\'',
    }
    for _i, p in ipairs(paths) do
        lines[#lines + 1] = p
    end
    lines[#lines + 1] = "__Q_FILES__"
    lines[#lines + 1] = 'printf "%s\\n" "$STEP_SEQ" > "$Q_STATE_DIR/last_seq"'
    lines[#lines + 1] = 'printf "%s\\n" "$STEP_FP" > "$Q_STATE_DIR/last_fp"'
    return table.concat(lines, "\n") .. "\n"
end

--- Immutable per-revision PowerShell delta downloader (parallel async-safe with .qpart).
function QTree.renderUpdateStepPs1(seq, ts, instance_id, fingerprint, diff)
    local paths = collectDiffPaths(diff)
    local lines = {
        string.format("# Q append-only delta step %04d (%s by %s, fp=%s)", seq, ts, instance_id, fingerprint),
        'param([switch]$Force, [string]$Q = (Join-Path $env:USERPROFILE "Q"), [string]$Remote = "gdrive:Q", [string]$StateDir = (Join-Path $env:LOCALAPPDATA "Q"))',
        '$ErrorActionPreference = "Stop"',
        'New-Item -ItemType Directory -Force -Path $Q, $StateDir | Out-Null',
        string.format('$StepSeq = %d', seq),
        string.format('$StepFp = "%s"', fingerprint),
        '$SeqFile = Join-Path $StateDir "last_seq"',
        '$LocalSeq = if (Test-Path $SeqFile) { [int](Get-Content $SeqFile -Raw).Trim() } else { 0 }',
        'if (-not $Force -and $LocalSeq -ge $StepSeq) { exit 0 }',
        '$Files = @(',
    }
    for _i, p in ipairs(paths) do
        local esc = p:gsub("'", "''")
        lines[#lines + 1] = "    '" .. esc .. "'"
    end
    lines[#lines + 1] = ')'
    lines[#lines + 1] = '$TmpList = [System.IO.Path]::GetTempFileName()'
    lines[#lines + 1] = 'try {'
    lines[#lines + 1] = '    Set-Content -Path $TmpList -Value $Files -Encoding utf8'
    lines[#lines + 1] = '    & rclone copy $Remote $Q --files-from $TmpList --transfers=6 --checkers=8 --partial-suffix=.qpart --exclude "*.sdr/**" --exclude "*.qpart" ' .. QTree.SECRET_EXCLUDES
    lines[#lines + 1] = '    if ($LASTEXITCODE -ne 0) { throw "rclone copy failed for step $StepSeq (exit $LASTEXITCODE)" }'
    lines[#lines + 1] = '    Set-Content -Path $SeqFile -Value $StepSeq -NoNewline -Encoding ascii'
    lines[#lines + 1] = '    Set-Content -Path (Join-Path $StateDir "last_fp") -Value $StepFp -NoNewline -Encoding ascii'
    lines[#lines + 1] = '} finally { Remove-Item -Force -ErrorAction SilentlyContinue $TmpList }'
    return table.concat(lines, "\n") .. "\n"
end

--- Header written ONCE to Q/.q/updates/q-update.sh; every future sync appends one apply_step line below it.
function QTree.masterUpdateHeaderSh()
    return table.concat({
        "#!/usr/bin/env bash",
        "# Q auto-generated append-only update script (Termux / Linux / macOS).",
        "# Usage:",
        "#   bash q-update.sh check    compare local cursor against Google Drive Q repository",
        "#   bash q-update.sh          download all missing/new revisions locally asynchronously (default)",
        "#   bash q-update.sh sync     download synchronously in foreground",
        "set -euo pipefail",
        'SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"',
        'Q="${Q:-$([ -d /storage/emulated/0 ] && echo /storage/emulated/0/Q || echo "$HOME/Q")}"',
        'Q_REMOTE="${Q_REMOTE:-gdrive:Q}"',
        'Q_STATE_DIR="${Q_STATE_DIR:-$HOME/.q-sync}"',
        'Q_LOG="${Q_LOG:-$HOME/q-sync.log}"',
        'MODE="${1:-async}"',
        'mkdir -p "$Q/.q/updates" "$Q_STATE_DIR"',
        'if [ "$MODE" = "async" ] && [ "${Q_ASYNC_WORKER:-0}" != "1" ]; then',
        '    Q_ASYNC_WORKER=1 nohup bash "$0" sync >> "$Q_LOG" 2>&1 </dev/null &',
        '    echo "Q async update started (pid=$!, log=$Q_LOG)"',
        '    exit 0',
        'fi',
        'if [ "${Q_REFRESHED:-0}" != "1" ] && command -v rclone >/dev/null 2>&1; then',
        '    rclone copy "$Q_REMOTE/.q/ledger.tsv" "$Q/.q" --transfers=2 >/dev/null 2>&1 || true',
        '    rclone copy "$Q_REMOTE/.q/updates" "$Q/.q/updates" --transfers=4 >/dev/null 2>&1 || true',
        '    if [ -f "$Q/.q/updates/q-update.sh" ]; then',
        '        Q_REFRESHED=1 exec bash "$Q/.q/updates/q-update.sh" "$MODE"',
        '    fi',
        'fi',
        'LOCAL_SEQ="$(cat "$Q_STATE_DIR/last_seq" 2>/dev/null || echo 0)"',
        'LATEST_SEQ=0',
        'PENDING=0',
        'APPLIED=0',
        'apply_step() {',
        '    local seq="$1" file="$2"',
        '    if [ "$seq" -gt "$LATEST_SEQ" ]; then LATEST_SEQ="$seq"; fi',
        '    if [ "$seq" -le "$LOCAL_SEQ" ]; then return 0; fi',
        '    if [ "$MODE" = "check" ]; then',
        '        PENDING=$((PENDING + 1))',
        '        echo "PENDING step $seq: $file"',
        '        return 0',
        '    fi',
        '    echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] applying step $seq ($file)"',
        '    Q="$Q" Q_REMOTE="$Q_REMOTE" Q_STATE_DIR="$Q_STATE_DIR" bash "$SCRIPT_DIR/$file"',
        '    LOCAL_SEQ="$(cat "$Q_STATE_DIR/last_seq" 2>/dev/null || echo "$seq")"',
        '    APPLIED=$((APPLIED + 1))',
        '}',
        'finish_summary() {',
        '    local rc=$?',
        '    if [ "$rc" -ne 0 ]; then exit "$rc"; fi',
        '    if [ "$MODE" = "check" ]; then',
        '        if [ "$PENDING" -eq 0 ]; then',
        '            echo "UP TO DATE (local seq=$LOCAL_SEQ, repo seq=$LATEST_SEQ)"',
        '            exit 0',
        '        else',
        '            echo "BEHIND: $PENDING step(s) pending (local seq=$LOCAL_SEQ, repo seq=$LATEST_SEQ)"',
        '            exit 10',
        '        fi',
        '    fi',
        '    echo "Q update done: applied $APPLIED step(s), now at seq=$LOCAL_SEQ (repo seq=$LATEST_SEQ)"',
        '}',
        'trap finish_summary EXIT',
        "",
        "# --- Appended revisions (auto-generated on every Q sync; never edited in place) ---",
    }, "\n") .. "\n"
end

function QTree.masterUpdateAppendLineSh(seq, step_base, added_n, updated_n, ts, instance_id)
    return string.format('apply_step %d "%s.sh" # %s %s +%d ~%d\n',
        seq, step_base, ts, instance_id, added_n or 0, updated_n or 0)
end

--- Header written ONCE to Q/.q/updates/q-update.ps1; every future sync appends one Apply-QStep line.
function QTree.masterUpdateHeaderPs1()
    return table.concat({
        "# Q auto-generated append-only update script (Windows PowerShell).",
        "# Usage:",
        "#   .\\q-update.ps1 -Check   compare local cursor against Google Drive Q repository",
        "#   .\\q-update.ps1          download all missing/new revisions locally asynchronously (default)",
        "#   .\\q-update.ps1 -Sync    download synchronously in foreground",
        'param([switch]$Check, [switch]$Sync, [switch]$Worker, [switch]$Refreshed, [string]$Q = (Join-Path $env:USERPROFILE "Q"), [string]$Remote = "gdrive:Q", [string]$StateDir = (Join-Path $env:LOCALAPPDATA "Q"))',
        '$ErrorActionPreference = "Stop"',
        'New-Item -ItemType Directory -Force -Path (Join-Path $Q ".q\\updates"), $StateDir | Out-Null',
        'if (-not $Check -and -not $Sync -and -not $Worker) {',
        '    $p = Start-Process -FilePath "powershell.exe" -WindowStyle Hidden -PassThru -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $PSCommandPath, "-Sync", "-Worker", "-Q", $Q, "-Remote", $Remote, "-StateDir", $StateDir)',
        '    Write-Output "Q async update started (pid=$($p.Id))"',
        '    exit 0',
        '}',
        'if (-not $Refreshed -and (Get-Command rclone -ErrorAction SilentlyContinue)) {',
        '    & rclone copy "$Remote/.q/ledger.tsv" (Join-Path $Q ".q") --transfers=2 2>$null | Out-Null',
        '    & rclone copy "$Remote/.q/updates" (Join-Path $Q ".q\\updates") --transfers=4 2>$null | Out-Null',
        '    $latestScript = Join-Path $Q ".q\\updates\\q-update.ps1"',
        '    if (Test-Path $latestScript) {',
        '        & $latestScript -Check:$Check -Sync:$Sync -Worker:$Worker -Refreshed -Q $Q -Remote $Remote -StateDir $StateDir',
        '        exit $LASTEXITCODE',
        '    }',
        '}',
        '$SeqFile = Join-Path $StateDir "last_seq"',
        '$script:LocalSeq = if (Test-Path $SeqFile) { [int](Get-Content $SeqFile -Raw).Trim() } else { 0 }',
        '$script:Pending = 0',
        '$script:Applied = 0',
        'function Apply-QStep([int]$Seq, [string]$File) {',
        '    if ($Seq -le $script:LocalSeq) { return }',
        '    if ($Check) { $script:Pending++; Write-Output "PENDING step ${Seq}: $File"; return }',
        '    $stepPath = Join-Path $PSScriptRoot $File',
        '    & $stepPath -Q $Q -Remote $Remote -StateDir $StateDir',
        '    $script:LocalSeq = if (Test-Path $SeqFile) { [int](Get-Content $SeqFile -Raw).Trim() } else { $Seq }',
        '    $script:Applied++',
        '}',
        "",
        "# --- Appended revisions (auto-generated on every Q sync; never edited in place) ---",
    }, "\n") .. "\n"
end

function QTree.masterUpdateAppendLinePs1(seq, step_base, added_n, updated_n, ts, instance_id)
    return string.format('Apply-QStep %d "%s.ps1" # %s %s +%d ~%d\n',
        seq, step_base, ts, instance_id, added_n or 0, updated_n or 0)
end

-- Folder tree for lists of paths (update status, entanglement) -------------------------------------
-- Lists of changed files are shown as a hierarchy, like a file browser: folders first, each with how
-- many files it holds, opened and closed by tap. A folder holding only one folder is shown joined
-- ("a/b/c"), like an IDE's compact folders.

--- Tree of `entries` (each a table with `.path`, "dir/sub/file").
-- Node: { name, path, dirs = {node...}, files = {{ name, entry }...}, count = files below }.
-- opts.keep_top: top-level folders are never joined with what they hold (group folders).
function QTree.pathTree(entries, opts)
    local function newNode(name, path) return { name = name, path = path, dirs = {}, files = {}, count = 0, by = {} } end
    local root = newNode("", "")
    for _, e in ipairs(entries or {}) do
        local parts = {}
        for p in tostring(e.path):gmatch("[^/]+") do parts[#parts + 1] = p end
        local node = root
        root.count = root.count + 1
        for i = 1, #parts - 1 do
            local name = parts[i]
            local child = node.by[name]
            if not child then
                child = newNode(name, node.path == "" and name or (node.path .. "/" .. name))
                node.by[name] = child
                node.dirs[#node.dirs + 1] = child
            end
            child.count = child.count + 1
            node = child
        end
        node.files[#node.files + 1] = { name = parts[#parts] or tostring(e.path), entry = e }
    end
    local keep_top = opts and opts.keep_top
    local function finish(node, depth)
        node.by = nil
        for i, d in ipairs(node.dirs) do
            finish(d, depth + 1)
            -- compact: a folder whose only content is one folder becomes "a/b"
            while not (keep_top and depth == 0) and #d.files == 0 and #d.dirs == 1 do
                local only = d.dirs[1]
                d = { name = d.name .. "/" .. only.name, path = only.path, dirs = only.dirs, files = only.files, count = only.count }
            end
            node.dirs[i] = d
        end
        table.sort(node.dirs, function(a, b) return a.name:lower() < b.name:lower() end)
        table.sort(node.files, function(a, b) return a.name:lower() < b.name:lower() end)
    end
    finish(root, 0)
    return root
end

--- The visible rows of a tree: folders first, then files; a folder's content only when
-- `expanded[folder.path]` is true. Row: { depth, kind = "dir"|"file", name, path, count, open, entry }.
function QTree.treeRows(node, expanded, depth, out)
    expanded, depth, out = expanded or {}, depth or 0, out or {}
    for _, d in ipairs(node.dirs) do
        local open = expanded[d.path] and true or false
        out[#out + 1] = { depth = depth, kind = "dir", name = d.name, path = d.path, count = d.count, open = open }
        if open then QTree.treeRows(d, expanded, depth + 1, out) end
    end
    for _, f in ipairs(node.files) do
        out[#out + 1] = { depth = depth, kind = "file", name = f.name, path = f.entry.path, entry = f.entry }
    end
    return out
end

--- Every folder path of a tree (for "Open all").
function QTree.treeDirs(node, out)
    out = out or {}
    for _, d in ipairs(node.dirs) do
        out[#out + 1] = d.path
        QTree.treeDirs(d, out)
    end
    return out
end

return QTree
