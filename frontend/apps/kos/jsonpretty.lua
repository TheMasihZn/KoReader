-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
JsonPretty: pure-Lua RFC 8259 JSON & JSONL/NDJSON parser, lossless pretty-printer,
minifier, stats counter, and search helper for UniOS.

Zero external dependencies (works identically under stock Lua 5.1-5.4 and LuaJIT):
  * Preserves exact JSON kinds: distinguishes empty {} vs empty [], keeps null,
    preserves exact number lexemes and original object key order (lossless).
  * Handles \uXXXX Unicode escapes including UTF-16 surrogate pairs -> UTF-8.
  * Reports exact line:column errors on malformed JSON.
  * Supports multi-record .jsonl / .ndjson streams and .record-wrapped JSON files.
]]

local JsonPretty = {}

local ok_rh, RecordHeader = pcall(require, "apps/kos/recordheader")
if not ok_rh then
    -- Fallback when tested standalone from repo root via dofile()
    local ok2, rh2 = pcall(dofile, "frontend/apps/kos/recordheader.lua")
    if ok2 then RecordHeader = rh2 else RecordHeader = nil end
end

---------------------------------------------------------------- UTF-8 helpers

local function codepointToUtf8(cp)
    if cp <= 0x7F then
        return string.char(cp)
    elseif cp <= 0x7FF then
        return string.char(
            0xC0 + math.floor(cp / 0x40),
            0x80 + (cp % 0x40)
        )
    elseif cp <= 0xFFFF then
        return string.char(
            0xE0 + math.floor(cp / 0x1000),
            0x80 + (math.floor(cp / 0x40) % 0x40),
            0x80 + (cp % 0x40)
        )
    elseif cp <= 0x10FFFF then
        return string.char(
            0xF0 + math.floor(cp / 0x40000),
            0x80 + (math.floor(cp / 0x1000) % 0x40),
            0x80 + (math.floor(cp / 0x40) % 0x40),
            0x80 + (cp % 0x40)
        )
    end
    return "?"
end

local ESCAPE_MAP = {
    ['"']  = '\\"',
    ['\\'] = '\\\\',
    ['\b'] = '\\b',
    ['\f'] = '\\f',
    ['\n'] = '\\n',
    ['\r'] = '\\r',
    ['\t'] = '\\t',
}

local function encodeString(s)
    local out = s:gsub('[%z\1-\31"\\]', function(c)
        return ESCAPE_MAP[c] or string.format("\\u%04x", c:byte())
    end)
    return '"' .. out .. '"'
end

---------------------------------------------------------------- RFC 8259 parser

local function lineCol(src, pos)
    local line, col = 1, 1
    local limit = math.min(pos - 1, #src)
    for i = 1, limit do
        if src:byte(i) == 10 then
            line = line + 1
            col = 1
        else
            col = col + 1
        end
    end
    return line, col
end

local function parseError(src, pos, msg)
    local line, col = lineCol(src, pos)
    return nil, string.format("Line %d, Col %d: %s", line, col, msg)
end

local function skipWs(src, pos)
    local _, e = src:find("^[ \t\r\n]*", pos)
    return (e or (pos - 1)) + 1
end

local parseValue -- forward

local function parseString(src, pos)
    -- pos points at opening '"'
    local i = pos + 1
    local n = #src
    local parts = {}
    local start = i
    while i <= n do
        local b = src:byte(i)
        if b == 34 then -- '"'
            if i > start then parts[#parts + 1] = src:sub(start, i - 1) end
            return table.concat(parts), i + 1
        elseif b == 92 then -- '\'
            if i > start then parts[#parts + 1] = src:sub(start, i - 1) end
            i = i + 1
            if i > n then return parseError(src, i, "unterminated escape sequence") end
            local esc = src:sub(i, i)
            if esc == '"' or esc == "\\" or esc == "/" then
                parts[#parts + 1] = esc
                i = i + 1
            elseif esc == "b" then parts[#parts + 1] = "\b"; i = i + 1
            elseif esc == "f" then parts[#parts + 1] = "\f"; i = i + 1
            elseif esc == "n" then parts[#parts + 1] = "\n"; i = i + 1
            elseif esc == "r" then parts[#parts + 1] = "\r"; i = i + 1
            elseif esc == "t" then parts[#parts + 1] = "\t"; i = i + 1
            elseif esc == "u" then
                local hex = src:sub(i + 1, i + 4)
                if #hex < 4 or not hex:match("^[0-9a-fA-F]+$") then
                    return parseError(src, i, "invalid \\uXXXX escape")
                end
                local cp = tonumber(hex, 16)
                i = i + 5
                -- Handle UTF-16 surrogate pair
                if cp >= 0xD800 and cp <= 0xDBFF and src:sub(i, i + 1) == "\\u" then
                    local hex2 = src:sub(i + 2, i + 5)
                    local lo = (#hex2 == 4 and hex2:match("^[0-9a-fA-F]+$")) and tonumber(hex2, 16) or nil
                    if lo and lo >= 0xDC00 and lo <= 0xDFFF then
                        cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                        i = i + 6
                    end
                end
                parts[#parts + 1] = codepointToUtf8(cp)
            else
                return parseError(src, i, "invalid escape '\\" .. esc .. "'")
            end
            start = i
        elseif b < 0x20 then
            return parseError(src, i, "unescaped control character in string")
        else
            i = i + 1
        end
    end
    return parseError(src, pos, "unterminated string")
end

local function parseNumber(src, pos)
    local s, e = src:find("^%-?%d+%.?%d*[eE]?[%+%-]?%d*", pos)
    if not s then return parseError(src, pos, "invalid number") end
    local raw = src:sub(s, e)
    -- RFC 8259: disallow leading zeros like 01, trailing dot like 1., bare exponent like 1e
    if raw:match("^%-?0%d") or raw:match("%.$") or raw:match("[eE][%+%-]?$") then
        return parseError(src, pos, "malformed number '" .. raw .. "'")
    end
    local num = tonumber(raw)
    if not num then return parseError(src, pos, "invalid number '" .. raw .. "'") end
    return { kind = "number", value = num, raw = raw }, e + 1
end

local function parseArray(src, pos, depth)
    if depth > 256 then return parseError(src, pos, "maximum nesting depth (256) exceeded") end
    local items = {}
    pos = skipWs(src, pos + 1)
    if src:sub(pos, pos) == "]" then
        return { kind = "array", items = items }, pos + 1
    end
    while true do
        local val, next_or_err = parseValue(src, pos, depth + 1)
        if not val then return nil, next_or_err end
        items[#items + 1] = val
        pos = skipWs(src, next_or_err)
        local ch = src:sub(pos, pos)
        if ch == "]" then
            return { kind = "array", items = items }, pos + 1
        elseif ch == "," then
            pos = skipWs(src, pos + 1)
        else
            return parseError(src, pos, "expected ',' or ']' in array")
        end
    end
end

local function parseObject(src, pos, depth)
    if depth > 256 then return parseError(src, pos, "maximum nesting depth (256) exceeded") end
    local entries = {} -- ordered { { key = str, value = node }, ... }
    pos = skipWs(src, pos + 1)
    if src:sub(pos, pos) == "}" then
        return { kind = "object", entries = entries }, pos + 1
    end
    while true do
        if src:sub(pos, pos) ~= '"' then
            return parseError(src, pos, "expected string key in object")
        end
        local key, next_or_err = parseString(src, pos)
        if not key then return nil, next_or_err end
        pos = skipWs(src, next_or_err)
        if src:sub(pos, pos) ~= ":" then
            return parseError(src, pos, "expected ':' after object key")
        end
        pos = skipWs(src, pos + 1)
        local val, after_val = parseValue(src, pos, depth + 1)
        if not val then return nil, after_val end
        entries[#entries + 1] = { key = key, value = val }
        pos = skipWs(src, after_val)
        local ch = src:sub(pos, pos)
        if ch == "}" then
            return { kind = "object", entries = entries }, pos + 1
        elseif ch == "," then
            pos = skipWs(src, pos + 1)
        else
            return parseError(src, pos, "expected ',' or '}' in object")
        end
    end
end

parseValue = function(src, pos, depth)
    pos = skipWs(src, pos)
    if pos > #src then return parseError(src, pos, "unexpected end of JSON") end
    local ch = src:sub(pos, pos)
    if ch == "{" then
        return parseObject(src, pos, depth)
    elseif ch == "[" then
        return parseArray(src, pos, depth)
    elseif ch == '"' then
        local str, next_or_err = parseString(src, pos)
        if not str then return nil, next_or_err end
        return { kind = "string", value = str }, next_or_err
    elseif ch == "-" or (ch >= "0" and ch <= "9") then
        return parseNumber(src, pos)
    elseif src:sub(pos, pos + 3) == "true" then
        return { kind = "boolean", value = true }, pos + 4
    elseif src:sub(pos, pos + 4) == "false" then
        return { kind = "boolean", value = false }, pos + 5
    elseif src:sub(pos, pos + 3) == "null" then
        return { kind = "null" }, pos + 4
    else
        return parseError(src, pos, "unexpected character '" .. ch .. "'")
    end
end

--- Parses a single RFC 8259 JSON document into a lossless AST node.
-- Strips optional UTF-8 BOM. Returns `node` or `nil, error_message`.
function JsonPretty.parse(src)
    if type(src) ~= "string" then return nil, "JSON input must be a string" end
    if src:sub(1, 3) == "\239\187\191" then src = src:sub(4) end
    local node, next_or_err = parseValue(src, 1, 0)
    if not node then return nil, next_or_err end
    local tail = skipWs(src, next_or_err)
    if tail <= #src then
        return parseError(src, tail, "unexpected trailing content")
    end
    return node
end

--- Parses a .jsonl / .ndjson multi-record stream (one JSON value per non-blank line).
-- Returns `{ kind = "jsonl", records = { node1, node2, ... } }` or `nil, err`.
function JsonPretty.parseJsonl(src)
    if type(src) ~= "string" then return nil, "JSONL input must be a string" end
    if src:sub(1, 3) == "\239\187\191" then src = src:sub(4) end
    local records = {}
    local line_no = 0
    for line in (src .. "\n"):gmatch("(.-)\n") do
        line_no = line_no + 1
        local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
        if trimmed ~= "" then
            local node, err = JsonPretty.parse(trimmed)
            if not node then
                return nil, string.format("JSONL record line %d: %s", line_no, tostring(err))
            end
            records[#records + 1] = node
        end
    end
    if #records == 0 then return nil, "empty JSONL document" end
    return { kind = "jsonl", records = records }
end

--- Smart parser: strips optional `.record` header losslessly, parses as JSON,
-- or falls back to JSONL when multi-line newline-delimited JSON is detected.
-- Returns `node, err, record_header`.
function JsonPretty.parseAny(src, is_jsonl_hint)
    if type(src) ~= "string" then return nil, "input must be a string", nil end
    local header, body = nil, src
    if RecordHeader then
        local h, b = RecordHeader.split(src)
        if h then header, body = h, b end
    end
    if is_jsonl_hint then
        local jl, jerr = JsonPretty.parseJsonl(body)
        if jl then return jl, nil, header end
        -- Single pretty-printed JSON saved with .jsonl extension? Try normal JSON too
        local single = JsonPretty.parse(body)
        if single then return single, nil, header end
        return nil, jerr, header
    end
    local node, err = JsonPretty.parse(body)
    if node then return node, nil, header end
    -- Auto-detect JSONL if there are multiple non-empty lines
    if body:find("\n", 1, true) then
        local jl = JsonPretty.parseJsonl(body)
        if jl and #jl.records >= 2 then
            return jl, nil, header
        end
    end
    return nil, err, header
end

---------------------------------------------------------------- formatter (pretty & minify)

local function isPrimitive(node)
    local k = node.kind
    return k == "string" or k == "number" or k == "boolean" or k == "null"
end

local function formatInlinePrimitive(node)
    local k = node.kind
    if k == "string" then return encodeString(node.value)
    elseif k == "number" then return node.raw or tostring(node.value)
    elseif k == "boolean" then return node.value and "true" or "false"
    elseif k == "null" then return "null"
    end
    return ""
end

local function formatNode(node, level, indent_str, sort_keys, max_inline, out)
    local k = node.kind
    if isPrimitive(node) then
        out[#out + 1] = formatInlinePrimitive(node)
        return
    end
    local compact = (indent_str == nil)
    if k == "array" then
        local items = node.items
        if #items == 0 then
            out[#out + 1] = "[]"
            return
        end
        -- Compact inline leaf array for readability on narrow phone screens (e.g. [1, 2, 3])
        if not compact and max_inline > 0 and #items <= 8 then
            local all_prim = true
            local parts = {}
            local len = 2
            for i = 1, #items do
                if not isPrimitive(items[i]) then all_prim = false; break end
                local s = formatInlinePrimitive(items[i])
                parts[i] = s
                len = len + #s + (i > 1 and 2 or 0)
                if len > max_inline then all_prim = false; break end
            end
            if all_prim then
                out[#out + 1] = "[" .. table.concat(parts, ", ") .. "]"
                return
            end
        end
        out[#out + 1] = compact and "[" or "[\n"
        local child_pad = compact and "" or string.rep(indent_str, level + 1)
        for i = 1, #items do
            if not compact then out[#out + 1] = child_pad end
            formatNode(items[i], level + 1, indent_str, sort_keys, max_inline, out)
            if i < #items then out[#out + 1] = "," end
            if not compact then out[#out + 1] = "\n" end
        end
        if not compact then out[#out + 1] = string.rep(indent_str, level) end
        out[#out + 1] = "]"
    elseif k == "object" then
        local entries = node.entries
        if #entries == 0 then
            out[#out + 1] = "{}"
            return
        end
        local ordered = entries
        if sort_keys then
            ordered = {}
            for i = 1, #entries do ordered[i] = entries[i] end
            table.sort(ordered, function(a, b) return a.key < b.key end)
        end
        out[#out + 1] = compact and "{" or "{\n"
        local child_pad = compact and "" or string.rep(indent_str, level + 1)
        local sep = compact and ":" or ": "
        for i = 1, #ordered do
            local e = ordered[i]
            if not compact then out[#out + 1] = child_pad end
            out[#out + 1] = encodeString(e.key)
            out[#out + 1] = sep
            formatNode(e.value, level + 1, indent_str, sort_keys, max_inline, out)
            if i < #ordered then out[#out + 1] = "," end
            if not compact then out[#out + 1] = "\n" end
        end
        if not compact then out[#out + 1] = string.rep(indent_str, level) end
        out[#out + 1] = "}"
    elseif k == "jsonl" then
        for i, rec in ipairs(node.records) do
            if not compact then
                if i > 1 then out[#out + 1] = "\n" end
                out[#out + 1] = string.format("// [%d/%d]\n", i, #node.records)
            elseif i > 1 then
                out[#out + 1] = "\n"
            end
            formatNode(rec, 0, indent_str, sort_keys, max_inline, out)
        end
    end
end

--- Pretty-prints a JSON/JSONL string or AST node.
-- opts: { indent = 2 (number or string), sort_keys = false, max_inline = 48, is_jsonl = false }
-- Returns `formatted_string, node, record_header` or `nil, err`.
function JsonPretty.pretty(input, opts)
    opts = opts or {}
    local node, err, header
    if type(input) == "table" and input.kind then
        node = input
    else
        node, err, header = JsonPretty.parseAny(input, opts.is_jsonl)
        if not node then return nil, err end
    end
    local indent = opts.indent
    local indent_str
    if type(indent) == "string" then
        indent_str = indent
    else
        indent_str = string.rep(" ", math.max(1, math.floor(indent or 2)))
    end
    local max_inline = opts.max_inline
    if max_inline == nil then max_inline = 48 end
    local out = {}
    formatNode(node, 0, indent_str, opts.sort_keys == true, max_inline, out)
    return table.concat(out), node, header
end

--- Minifies a JSON/JSONL string or AST node losslessly.
function JsonPretty.minify(input, opts)
    opts = opts or {}
    local node, err, header
    if type(input) == "table" and input.kind then
        node = input
    else
        node, err, header = JsonPretty.parseAny(input, opts.is_jsonl)
        if not node then return nil, err end
    end
    local out = {}
    formatNode(node, 0, nil, opts.sort_keys == true, 0, out)
    return table.concat(out), node, header
end

--- Reassembles formatted JSON with any original `.record` header losslessly.
function JsonPretty.reassemble(header, json_body)
    if header and RecordHeader then
        return RecordHeader.assemble(header, json_body)
    end
    return json_body
end

--- Computes structural stats for display in the viewer subtitle.
function JsonPretty.stats(node)
    local st = { kind = node and node.kind or "unknown", keys = 0, items = 0, depth = 0, nodes = 0, records = 0 }
    local function walk(n, d)
        if not n then return end
        st.nodes = st.nodes + 1
        if d > st.depth then st.depth = d end
        if n.kind == "object" then
            st.keys = st.keys + #n.entries
            for _, e in ipairs(n.entries) do walk(e.value, d + 1) end
        elseif n.kind == "array" then
            st.items = st.items + #n.items
            for _, item in ipairs(n.items) do walk(item, d + 1) end
        elseif n.kind == "jsonl" then
            st.records = #n.records
            for _, rec in ipairs(n.records) do walk(rec, d + 1) end
        end
    end
    walk(node, 1)
    return st
end

--- Human-readable one-line summary for the JSON viewer header.
function JsonPretty.summary(node)
    local st = JsonPretty.stats(node)
    if st.kind == "jsonl" then
        return string.format("JSONL · %d records · %d keys · depth %d", st.records, st.keys, st.depth)
    elseif st.kind == "object" then
        local top_k = node.entries and #node.entries or 0
        return string.format("JSON object · %d top keys (%d total) · depth %d", top_k, st.keys, st.depth)
    elseif st.kind == "array" then
        local top_n = node.items and #node.items or 0
        return string.format("JSON array · %d items · depth %d", top_n, st.depth)
    end
    return string.format("JSON %s", st.kind)
end

--- Case-insensitive line search in formatted JSON text.
-- Returns `{ { line = n, text = s }, ... }`.
function JsonPretty.search(formatted, query)
    if type(formatted) ~= "string" or type(query) ~= "string" or query == "" then return {} end
    local lq = query:lower()
    local hits = {}
    local line_no = 0
    for line in (formatted .. "\n"):gmatch("(.-)\n") do
        line_no = line_no + 1
        if line:lower():find(lq, 1, true) then
            hits[#hits + 1] = { line = line_no, text = line }
        end
    end
    return hits
end

return JsonPretty
