-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Lossless .record header construct & centralized custom file-type detection for UniOS.

Pure Lua (Lua 5.1-5.4 / LuaJIT), zero UI dependencies, tiny footprint.

Format (prepend to any text/custom file, or store as `<filename>.record` for binary files
when a separate sidecar is needed instead of a noisy `.sdr/` folder):

    ---record
    type: formulas
    sdr.page: 3
    sdr.percent: 0.42
    ---
    <original file body, preserved byte-for-byte lossless>

Invariants:
  * Lossless: split(assemble(header, body)) reproduces `header` and exact `body` byte-for-byte.
  * Deterministic: header keys are sorted byte-wise (equal metadata => byte-equal file).
  * Self-describing: any new custom file type declares `type: <id>` in its header and is
    detected automatically by the centralized APK's FileHandlers registry.
]]

local RecordHeader = {}

RecordHeader.OPEN = "---record"
RecordHeader.CLOSE = "---"

--- Centralized registry of known custom & OS file types (extension -> canonical type id).
RecordHeader.TYPES = {
    record   = "record",
    formulas = "formulas",
    tex      = "latex",
    latex    = "latex",
    ltx      = "latex",
    snapshot = "snapshot",
    prompt   = "prompt",
    svg      = "svg",
    csv      = "sheet",
    tsv      = "sheet",
    xlsx     = "sheet",
    json     = "json",
    jsonl    = "json",
    ndjson   = "json",
    geojson  = "json",
    q        = "qnote",
    music    = "music",
}

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function encodeValue(v)
    if type(v) == "boolean" or type(v) == "number" then return tostring(v) end
    local s = tostring(v)
    if s:find("[\r\n\"\\]") or s:match("^%s") or s:match("%s$") or s == "" then
        return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\r", "\\r"):gsub("\n", "\\n") .. '"'
    end
    return s
end

local function decodeValue(raw)
    raw = trim(raw)
    if raw == "true" then return true end
    if raw == "false" then return false end
    local q = raw:match('^"(.*)"$')
    if q then
        return (q:gsub("\\n", "\n"):gsub("\\r", "\r"):gsub('\\"', '"'):gsub("\\\\", "\\"))
    end
    local n = tonumber(raw)
    if n and raw:match("^[%-+]?%d+%.?%d*[eE]?[%-+]?%d*$") then return n end
    return raw
end

--- Losslessly splits `text` into `header_table, body`.
-- If `text` does not begin with a `---record` block, returns `nil, text` untouched.
function RecordHeader.split(text)
    if type(text) ~= "string" then return nil, "" end
    local eol = text:match("^%-%-%-record(\r?\n)")
    if not eol then return nil, text end
    local pos = #RecordHeader.OPEN + #eol + 1
    local header = {}
    local n = #text
    while pos <= n do
        local nl = text:find("\n", pos, true)
        local line_end = nl and (nl - 1) or n
        local line = text:sub(pos, line_end):gsub("\r$", "")
        local next_pos = nl and (nl + 1) or (n + 1)
        if line == RecordHeader.CLOSE then
            return header, text:sub(next_pos)
        end
        if line ~= "" and line:sub(1, 1) ~= "#" and line:sub(1, 1) ~= "%" then
            local k, v = line:match("^([%w_%-%.]+)%s*:%s*(.*)$")
            if k then
                header[k] = decodeValue(v)
            end
        end
        pos = next_pos
    end
    -- Unterminated header: preserve raw bytes losslessly
    return nil, text
end

--- Assembles `header_table` + `body` into a deterministic, lossless `.record` text.
function RecordHeader.assemble(header, body)
    body = body or ""
    if not header or next(header) == nil then return body end
    local keys = {}
    for k in pairs(header) do keys[#keys + 1] = k end
    table.sort(keys)
    local lines = { RecordHeader.OPEN }
    for _, k in ipairs(keys) do
        lines[#lines + 1] = k .. ": " .. encodeValue(header[k])
    end
    lines[#lines + 1] = RecordHeader.CLOSE
    return table.concat(lines, "\n") .. "\n" .. body
end

--- Embeds `.sdr` key-value metadata inside the `.record` header of `text` losslessly.
function RecordHeader.attachSdr(text, sdr)
    local header, body = RecordHeader.split(text)
    header = header or {}
    -- Replace previous sdr.* keys cleanly while preserving all other header keys
    for k in pairs(header) do
        if k:sub(1, 4) == "sdr." then header[k] = nil end
    end
    for k, v in pairs(sdr or {}) do
        header["sdr." .. tostring(k)] = v
    end
    return RecordHeader.assemble(header, body)
end

--- Extracts `.sdr` key-value metadata stored inside a `.record` header (or nil if none).
function RecordHeader.extractSdr(text)
    local header = RecordHeader.split(text)
    if not header then return nil end
    local sdr, any = {}, false
    for k, v in pairs(header) do
        if k:sub(1, 4) == "sdr." then
            sdr[k:sub(5)] = v
            any = true
        end
    end
    return any and sdr or nil
end

--- Lossless same-name sidecar path using the `.record` construct (for binary files like PDF/EPUB).
function RecordHeader.sidecarPath(path)
    if type(path) ~= "string" or path == "" then return nil end
    if path:lower():match("%.record$") then return path end
    return path .. ".record"
end

--- Centralized file-type detection:
-- 1) Explicit `type:` inside a `---record` header
-- 2) Lightweight content signatures (first few lines)
-- 3) Extension lookup in RecordHeader.TYPES
function RecordHeader.detectType(path, head_text)
    if type(head_text) == "string" and head_text ~= "" then
        local header, body = RecordHeader.split(head_text)
        if header and type(header.type) == "string" and header.type ~= "" then
            return header.type:lower()
        end
        local sample = body or head_text
        if sample:find("<svg", 1, true) then return "svg" end
        if sample:find("\\documentclass", 1, true) or sample:find("\\begin{", 1, true) then return "latex" end
        if sample:find("[KNOWN PHYSICS]", 1, true) or sample:find("[MASIH HYPOTHESIS]", 1, true) then return "formulas" end
        if sample:match("^%s*%- t:%s*%d+") then return "record" end
        if sample:match('^%s*{%s*"') or sample:match('^%s*{%s*}') or sample:match('^%s*%[%s*[{%"%d%-tfn%]]') then
            return "json"
        end
    end
    if type(path) == "string" then
        local ext = path:match("%.([^/%.]+)$")
        if ext then
            ext = ext:lower()
            if RecordHeader.TYPES[ext] then return RecordHeader.TYPES[ext] end
            -- the shared list, where new types are added (not there when this file is used alone)
            local ok, entry = pcall(function() return require("apps/kos/filetypes").find(path:match("[^/]*$")) end)
            return ok and entry and entry.type ~= "" and entry.type or ext
        end
    end
    return nil
end

return RecordHeader
