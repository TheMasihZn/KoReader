-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
GDriveUI: Pure-Lua core for the sidebar-free Google Drive workspace inside UniOS.

Re-implements Masih's target Drive workspace layout (no left navigation drawer; full-width
path breadcrumb bar + "Get answers from Drive" AI bar + Ask Gemini / Suggest file moves /
Type / People / Modified / Source chips + sortable Name / Owner / Date modified / File size
table & grid view, backed by `/sdcard/Q` + `rclone lsjson gdrive:Q`).

Rules enforced:
  * Hides all `.sdr` sidecar directories and `.qpart` partial transfers.
  * Never blocks UI on cloud calls: merges local Q filesystem entries with cached/async
    `rclone lsjson` metadata (`source = "synced" | "local" | "gdrive"`).
  * Deterministic `suggestFileMoves(entries)` proposes clean subfolder organization without
    moving anything until the user confirms.

Pure Lua 5.1-5.4 / LuaJIT, zero UI dependencies.
]]

local GDriveUI = {}

GDriveUI.TYPE_FILTERS     = { "all", "folders", "markdown", "images", "data", "books", "code" }
GDriveUI.PEOPLE_FILTERS   = { "all", "me", "cluster" }
GDriveUI.MODIFIED_FILTERS = { "any", "today", "7d", "30d" }
GDriveUI.SOURCE_FILTERS   = { "all", "local", "gdrive", "synced" }

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Normalizes a relative subpath inside Q/Drive (blocks `..` and strips leading/trailing `/`).
function GDriveUI.normalizeSubpath(subpath)
    local p = tostring(subpath or ""):gsub("\\", "/")
    local parts = {}
    for seg in p:gmatch("[^/]+") do
        if seg == ".." then
            if #parts > 0 then table.remove(parts) end
        elseif seg ~= "." and seg ~= "" then
            parts[#parts + 1] = seg
        end
    end
    return table.concat(parts, "/")
end

--- Returns true iff a filename should be hidden (`.sdr`, `.qpart`, `.`, `..`, `.q` internal).
function GDriveUI.isHiddenName(name, show_internal)
    name = tostring(name or "")
    if name == "" or name == "." or name == ".." then return true end
    local lower = name:lower()
    if lower:match("%.sdr$") or lower:match("%.qpart$") then return true end
    if not show_internal and (name == ".q" or name == ".git" or lower:match("%.md%.q$")) then
        return true
    end
    return false
end

--- Classifies an entry into a Drive category + compact visual badge matching the screenshot.
function GDriveUI.classifyEntry(name, is_dir)
    if is_dir then
        return "folders", "DIR"
    end
    local ext = tostring(name or ""):match("%.([^%.]+)$")
    ext = ext and ext:lower() or ""
    if ext == "md" or ext == "markdown" or ext == "txt" or ext == "org" then
        return "markdown", "M+"
    elseif ext == "png" or ext == "jpg" or ext == "jpeg" or ext == "webp" or ext == "svg" or ext == "gif" then
        return "images", ext:upper()
    elseif ext == "json" or ext == "jsonl" or ext == "ndjson" or ext == "geojson" or ext == "csv" or ext == "embedded" or ext == "partial" then
        return "data", (ext == "jsonl" and "JSONL" or "JSON")
    elseif ext == "pdf" or ext == "epub" or ext == "djvu" or ext == "fb2" or ext == "cbz" then
        return "books", ext:upper()
    elseif ext == "lua" or ext == "py" or ext == "kt" or ext == "java" or ext == "sh" or ext == "ps1" or ext == "tex" or ext == "formulas" or ext == "kos" or ext == "record" then
        return "code", ext:upper():sub(1, 4)
    end
    return "other", (ext ~= "" and ext:upper():sub(1, 4) or "FILE")
end

--- Formats byte sizes cleanly (`51 KB`, `3.2 MB`, `—` for folders).
function GDriveUI.formatSize(bytes, is_dir)
    if is_dir then return "—" end
    local n = tonumber(bytes) or 0
    if n < 1024 then
        return string.format("%d B", math.max(0, math.floor(n)))
    elseif n < 1024 * 1024 then
        return string.format("%d KB", math.max(1, math.floor(n / 1024 + 0.5)))
    elseif n < 1024 * 1024 * 1024 then
        return string.format("%.1f MB", n / (1024 * 1024))
    end
    return string.format("%.2f GB", n / (1024 * 1024 * 1024))
end

--- Formats a Unix timestamp in Drive style (`17 Dec 2025 me`).
function GDriveUI.formatDate(mtime, owner)
    owner = owner or "me"
    local ts = tonumber(mtime)
    if not ts or ts <= 0 then
        return "— " .. owner
    end
    local d = os.date("*t", ts)
    if not d then return "— " .. owner end
    return string.format("%d %s %04d %s", d.day, MONTHS[d.month] or "Jan", d.year, owner)
end

--- Builds breadcrumb segments for the show-path bar (`... > () Q > Subfolder ▾`),
-- explicitly omitting any left sidebar menu.
function GDriveUI.buildBreadcrumbs(subpath, root_label)
    root_label = root_label or "() Q"
    local norm = GDriveUI.normalizeSubpath(subpath)
    if norm == "" then
        return {
            { label = root_label .. " ▾", subpath = "", is_current = true },
        }
    end
    local parts = {}
    for seg in norm:gmatch("[^/]+") do parts[#parts + 1] = seg end
    local crumbs = {}
    if #parts >= 3 then
        -- Collapse deep ancestors into `...` just like the screenshot (`... > () > Notebooks ▾`)
        local parent_sub = table.concat(parts, "/", 1, #parts - 2)
        crumbs[#crumbs + 1] = { label = "…", subpath = parent_sub, is_current = false }
        local mid_sub = table.concat(parts, "/", 1, #parts - 1)
        crumbs[#crumbs + 1] = { label = parts[#parts - 1], subpath = mid_sub, is_current = false }
        crumbs[#crumbs + 1] = { label = parts[#parts] .. " ▾", subpath = norm, is_current = true }
    else
        crumbs[#crumbs + 1] = { label = root_label, subpath = "", is_current = false }
        local acc = ""
        for i, seg in ipairs(parts) do
            acc = (acc == "") and seg or (acc .. "/" .. seg)
            local last = (i == #parts)
            crumbs[#crumbs + 1] = {
                label = last and (seg .. " ▾") or seg,
                subpath = acc,
                is_current = last,
            }
        end
    end
    return crumbs
end

--- Parses `rclone lsjson` output into normalized remote entry tables.
function GDriveUI.parseRcloneLsJson(raw_json)
    if type(raw_json) ~= "string" or trim(raw_json) == "" then return {} end
    local ok_jp, JsonPretty = pcall(require, "apps/kos/jsonpretty")
    if not ok_jp then
        local ok2, jp2 = pcall(dofile, "frontend/apps/kos/jsonpretty.lua")
        if ok2 then JsonPretty = jp2 end
    end
    if not JsonPretty then return {} end
    local node = JsonPretty.parse(raw_json)
    if not node or node.kind ~= "array" then return {} end
    local out = {}
    for _i, item in ipairs(node.items or {}) do
        if item.kind == "object" then
            local row = {}
            for _j, e in ipairs(item.entries or {}) do
                if e.value and (e.value.kind == "string" or e.value.kind == "number" or e.value.kind == "boolean") then
                    row[e.key] = e.value.value
                end
            end
            local name = row.Name or row.Path
            if type(name) == "string" and not GDriveUI.isHiddenName(name) then
                local is_dir = (row.IsDir == true)
                -- Parse ISO-8601 ModTime (`2025-12-17T10:20:30Z`) approximately to epoch
                local mtime = 0
                if type(row.ModTime) == "string" then
                    local Y, M, D, h, m, s = row.ModTime:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)")
                    if Y then
                        mtime = os.time({
                            year = tonumber(Y), month = tonumber(M), day = tonumber(D),
                            hour = tonumber(h), min = tonumber(m), sec = tonumber(s),
                        }) or 0
                    end
                end
                local kind, badge = GDriveUI.classifyEntry(name, is_dir)
                out[#out + 1] = {
                    name = name,
                    is_dir = is_dir,
                    size = tonumber(row.Size) or 0,
                    mtime = mtime,
                    owner = "me",
                    source = "gdrive",
                    kind = kind,
                    badge = badge,
                }
            end
        end
    end
    return out
end

--- Merges local Q directory entries with remote Google Drive entries into one unified list.
-- Any entry present in both becomes `source = "synced"`.
function GDriveUI.mergeEntries(local_entries, remote_entries)
    local by_name = {}
    local list = {}
    for _i, e in ipairs(local_entries or {}) do
        if not GDriveUI.isHiddenName(e.name) then
            local kind, badge = GDriveUI.classifyEntry(e.name, e.is_dir)
            local copy = {
                name = e.name,
                is_dir = e.is_dir and true or false,
                size = tonumber(e.size) or 0,
                mtime = tonumber(e.mtime) or 0,
                owner = e.owner or "me",
                source = e.source or "local",
                kind = kind,
                badge = badge,
            }
            by_name[copy.name] = copy
            list[#list + 1] = copy
        end
    end
    for _i, r in ipairs(remote_entries or {}) do
        if not GDriveUI.isHiddenName(r.name) then
            local existing = by_name[r.name]
            if existing then
                existing.source = "synced"
                if (existing.mtime or 0) == 0 and (r.mtime or 0) > 0 then
                    existing.mtime = r.mtime
                end
            else
                local kind, badge = GDriveUI.classifyEntry(r.name, r.is_dir)
                local copy = {
                    name = r.name,
                    is_dir = r.is_dir and true or false,
                    size = tonumber(r.size) or 0,
                    mtime = tonumber(r.mtime) or 0,
                    owner = r.owner or "me",
                    source = "gdrive",
                    kind = kind,
                    badge = badge,
                }
                by_name[copy.name] = copy
                list[#list + 1] = copy
            end
        end
    end
    return list
end

--- Applies search query, Type/People/Modified/Source chip filters, and column sorting.
-- `opts`: `{ query, type_filter, people_filter, modified_filter, source_filter, sort_by, sort_asc, now_ts }`
function GDriveUI.queryEntries(entries, opts)
    opts = opts or {}
    local q = trim(opts.query or ""):lower()
    local tf = opts.type_filter or "all"
    local pf = opts.people_filter or "all"
    local mf = opts.modified_filter or "any"
    local sf = opts.source_filter or "all"
    local sort_by = opts.sort_by or "name"
    local sort_asc = (opts.sort_asc ~= false)
    local now_ts = tonumber(opts.now_ts) or os.time()

    local max_age = nil
    if mf == "today" then max_age = 86400
    elseif mf == "7d" then max_age = 7 * 86400
    elseif mf == "30d" then max_age = 30 * 86400
    end

    local out = {}
    for _i, e in ipairs(entries or {}) do
        local ok = true
        if q ~= "" and not tostring(e.name or ""):lower():find(q, 1, true) then
            ok = false
        end
        if ok and tf ~= "all" and e.kind ~= tf then
            ok = false
        end
        if ok and pf ~= "all" and (e.owner or "me") ~= pf then
            ok = false
        end
        if ok and sf ~= "all" and (e.source or "local") ~= sf then
            ok = false
        end
        if ok and max_age then
            local mt = tonumber(e.mtime) or 0
            if mt <= 0 or (now_ts - mt) > max_age then
                ok = false
            end
        end
        if ok then
            out[#out + 1] = e
        end
    end

    table.sort(out, function(a, b)
        -- Folders stay grouped above files like Google Drive when sorting by name
        if (a.is_dir ~= b.is_dir) and sort_by == "name" then
            return a.is_dir
        end
        local va, vb
        if sort_by == "mtime" then
            va, vb = a.mtime or 0, b.mtime or 0
        elseif sort_by == "size" then
            va, vb = a.size or 0, b.size or 0
        else
            va, vb = tostring(a.name or ""):lower(), tostring(b.name or ""):lower()
        end
        if va == vb then
            return tostring(a.name or "") < tostring(b.name or "")
        end
        if sort_asc then return va < vb else return va > vb end
    end)

    return out
end

--- Powers the `[Suggest file moves]` chip: inspects loose files in a folder and proposes
-- clean thematic target directories (`Notebooks/`, `Media/`, `Data/`, `Books/`, `Code/`).
function GDriveUI.suggestFileMoves(entries, current_subpath)
    local cur = GDriveUI.normalizeSubpath(current_subpath)
    if cur ~= "" then
        -- Only suggest top-level decluttering or loose mixed folders
    end
    local bucket_for = {
        markdown = "Notebooks",
        images   = "Media",
        data     = "Data",
        books    = "Library",
        code     = "Scripts",
    }
    local proposals = {}
    for _i, e in ipairs(entries or {}) do
        if not e.is_dir then
            local target_dir = bucket_for[e.kind]
            if target_dir and cur:lower() ~= target_dir:lower() then
                proposals[#proposals + 1] = {
                    name = e.name,
                    from = (cur == "") and e.name or (cur .. "/" .. e.name),
                    to_dir = (cur == "") and target_dir or (cur .. "/" .. target_dir),
                    to = ((cur == "") and target_dir or (cur .. "/" .. target_dir)) .. "/" .. e.name,
                    reason = string.format("Group %s (%s) into %s/", e.badge, e.kind, target_dir),
                }
            end
        end
    end
    return proposals
end

--- Builds a concise context summary of the current folder for `✦ Ask Gemini` / `"Get answers from Drive"`.
function GDriveUI.buildGeminiPrompt(subpath, entries, question)
    local lines = {
        string.format("Google Drive / Q Workspace path: /Q/%s", GDriveUI.normalizeSubpath(subpath)),
        string.format("Visible items (%d):", #(entries or {})),
    }
    local limit = math.min(#(entries or {}), 40)
    for i = 1, limit do
        local e = entries[i]
        lines[#lines + 1] = string.format(
            "- [%s] %s (%s, %s, source=%s)",
            e.badge or "FILE",
            e.name,
            GDriveUI.formatSize(e.size, e.is_dir),
            GDriveUI.formatDate(e.mtime, e.owner),
            e.source or "local"
        )
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "User question: " .. trim(question or "Summarize this folder and highlight key files.")
    return table.concat(lines, "\n")
end

return GDriveUI
