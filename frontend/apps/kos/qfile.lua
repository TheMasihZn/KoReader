-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The .q file: one small text file per Q level, `level.q`, that any person or model reads first.
Pure Lua (5.1-5.5, LuaJIT); the file system is passed in. Spec: doc/qFractal.md.

Format: a header line, then typed sections. A section runs until the next line that starts
with "@" at the start of a line; a body line that itself starts with "@" is written "@@".

    #!q 1 Q2 phi=2 sealed=no clock=2026-12-21T14:10Z
    @prompt
    (how to read this level, for any model)
    @csv index
    address,path,kind,bytes,phi,lang,deferred
    Q2.notes.md,Q/Q/notes.md,file,120,2,,
    @tsv span
    2	open	2026-12-21	from menu
    @latex
    \phi_2 = \phi_1 + 1
    @md
    free text

Section types: prompt, csv, tsv, latex, md (others are kept as they are).

Prompts in names (deferred computation): a file or folder whose name starts with "!" is an
instruction for whichever model reads Q later ("!summarize in Persian.md"); its name and body
are the prompt. The answer goes, append-only, into the same name with "=" instead of "!"
("=summarize in Persian.md"). Until that file exists the task is pending.
Language tags in names: name.fa.md, name.it.md, name.de.md, name.ar.md, name.en.md.
]]

local QFile = {}

QFile.NAME = "level.q"
QFile.VERSION = 1
QFile.LANGS = { fa = true, en = true, it = true, de = true, ar = true }
QFile.COLUMNS = { "address", "path", "kind", "bytes", "phi", "lang", "deferred" }

local function join(a, b) return (a:sub(-1) == "/") and (a .. b) or (a .. "/" .. b) end

-- CSV (RFC 4180) -------------------------------------------------------------

local function csvField(v)
    v = v == nil and "" or tostring(v)
    if v:find('[,"\r\n]') then return '"' .. v:gsub('"', '""') .. '"' end
    return v
end

function QFile.csvLine(fields)
    local out = {}
    for i = 1, #fields do out[i] = csvField(fields[i]) end
    return table.concat(out, ",")
end

--- Parses CSV text into rows (lists of strings). Quoted fields may hold commas and newlines.
function QFile.parseCsv(text)
    local rows, row, field, i, n = {}, {}, {}, 1, #text
    local quoted = false
    while i <= n do
        local c = text:sub(i, i)
        if quoted then
            if c == '"' then
                if text:sub(i + 1, i + 1) == '"' then field[#field + 1] = '"'; i = i + 1 else quoted = false end
            else field[#field + 1] = c end
        elseif c == '"' then quoted = true
        elseif c == "," then row[#row + 1] = table.concat(field); field = {}
        elseif c == "\n" or c == "\r" then
            if c == "\r" and text:sub(i + 1, i + 1) == "\n" then i = i + 1 end
            row[#row + 1] = table.concat(field); field = {}
            rows[#rows + 1] = row; row = {}
        else field[#field + 1] = c end
        i = i + 1
    end
    if #field > 0 or #row > 0 then row[#row + 1] = table.concat(field); rows[#rows + 1] = row end
    return rows
end

--- CSV with a header row -> list of { column = value } records.
function QFile.records(text)
    local rows = QFile.parseCsv(text)
    local head, out = rows[1] or {}, {}
    for r = 2, #rows do
        local rec = {}
        for c = 1, #head do rec[head[c]] = rows[r][c] or "" end
        out[#out + 1] = rec
    end
    return out
end

-- container --------------------------------------------------------------------

--- Builds .q text. doc = { header = { key = value }, label = "Q2", sections = { { type, name, body } } }
function QFile.write(doc)
    local h = doc.header or {}
    local keys = {}
    for k in pairs(h) do keys[#keys + 1] = k end
    table.sort(keys)
    local head = { "#!q", tostring(QFile.VERSION), doc.label or "Q" }
    for _, k in ipairs(keys) do head[#head + 1] = k .. "=" .. tostring(h[k]):gsub("%s", "_") end
    local out = { table.concat(head, " ") }
    for _, s in ipairs(doc.sections or {}) do
        out[#out + 1] = "@" .. s.type .. (s.name and s.name ~= "" and (" " .. s.name) or "")
        local body = s.body or ""
        if body ~= "" then
            body = body:gsub("\n$", "")
            for line in (body .. "\n"):gmatch("([^\n]*)\n") do
                out[#out + 1] = line:sub(1, 1) == "@" and ("@" .. line) or line
            end
        end
    end
    return table.concat(out, "\n") .. "\n"
end

--- Parses .q text. Returns { version, label, header = {}, sections = { { type, name, body } } }.
function QFile.parse(text)
    local doc = { header = {}, sections = {} }
    local cur
    local first = true
    for line in (text:gsub("\r\n", "\n") .. (text:sub(-1) == "\n" and "" or "\n")):gmatch("([^\n]*)\n") do
        if first then
            first = false
            local v, label, rest = line:match("^#!q%s+(%d+)%s+(%S+)%s*(.*)$")
            if not v then return nil, "not a .q file" end
            doc.version, doc.label = tonumber(v), label
            for k, val in rest:gmatch("([%w_]+)=(%S*)") do doc.header[k] = val end
        elseif line:sub(1, 2) == "@@" then
            if cur then cur.lines[#cur.lines + 1] = line:sub(2) end
        elseif line:sub(1, 1) == "@" then
            local t, name = line:match("^@(%S+)%s*(.*)$")
            cur = { type = t, name = name ~= "" and name or nil, lines = {} }
            doc.sections[#doc.sections + 1] = cur
        elseif cur then
            cur.lines[#cur.lines + 1] = line
        end
    end
    for _, s in ipairs(doc.sections) do s.body = table.concat(s.lines, "\n"); s.lines = nil end
    return doc
end

--- First section of a type (and name, if given).
function QFile.section(doc, t, name)
    for _, s in ipairs(doc.sections) do
        if s.type == t and (name == nil or s.name == name) then return s end
    end
end

-- names --------------------------------------------------------------------------

--- What a name says: { deferred = "task"|"answer"|nil, prompt, lang, ext }.
function QFile.nameInfo(name)
    local info = {}
    local first = name:sub(1, 1)
    if first == "!" then info.deferred = "task" elseif first == "=" then info.deferred = "answer" end
    local base = info.deferred and name:sub(2) or name
    local stem, ext = base:match("^(.*)%.([^.]+)$")
    if not stem then stem = base end
    info.ext = ext
    local s2, lang = stem:match("^(.*)%.(%a%a)$")
    if lang and QFile.LANGS[lang] then info.lang = lang; stem = s2 end
    if info.deferred then info.prompt = stem end
    return info
end

--- The answer name of a task name ("!x.md" -> "=x.md").
function QFile.answerName(name) return "=" .. name:sub(2) end

-- level files ---------------------------------------------------------------------

QFile.PROMPT = [[
You are reading Q, a file system that is also an operating system computed by language models.
This file is level %s (phi = %d, %s). Read it before anything else in this folder.
1. Level Q (phi 0) is the current operating system; each folder Q inside is the version before. Files needed every time are kept here, at the top (pinned.tsv); a file.qlink in a lower level says where its file went (a dotted address).
2. .integral here holds every file of every deeper level, with its content (@file sections; @summary sections are summaries). Reading it equals reading all deeper levels: do not open Q/ unless .integral is missing. .integral.png holds the same bytes as colours.
3. Sealed levels are legacy: read them, never change or delete them; you may only append to .md, .tsv, .jsonl, .log, .stream and .srt files.
4. A name starting with "!" is a task left for you: its name and its text are the prompt. Write the answer, append-only, into the same name starting with "=" instead. Tasks pending in this level are marked "pending" in the index below.
5. The order of levels is phi, a step of formal entropy, not clock time; clock times are labels only.
6. Text may be in Persian, English, Italian, German or Arabic, and in mathematics (LaTeX); treat them as the same content. Addresses are dotted paths: Q2.notes.md = file notes.md two levels in.
7. Q/.q/master.json names the one device that may reshape Q; Q/pathMap.jsonl maps old addresses to new ones after each sink.
]]

--[[--
Builds the level.q text of level φ under root.
Lists the level's own files and folders (not deeper levels). Returns text, rows.
]]
function QFile.levelText(fs, root, phi, clock, sealed)
    local level = root
    for _ = 1, phi do level = join(level, "Q") end
    local label = phi == 0 and "Q" or ("Q" .. phi)
    local prefix = phi == 0 and "" or string.rep("Q/", phi)
    local rows = { QFile.csvLine(QFile.COLUMNS) }
    local pending = 0
    local function walk(dir, rel, depth)
        local names = fs.list(dir)
        local set = {}
        for _, n in ipairs(names) do set[n] = true end
        for _, name in ipairs(names) do
            local p = join(dir, name)
            local r = rel and (rel .. "/" .. name) or name
            local skip = rel == nil and (name == "Q" or name == ".q" or name == QFile.NAME)
            if not skip and not name:lower():match("%.sdr$") then
                local k = fs.kind(p)
                local info = QFile.nameInfo(name)
                local state = ""
                if info.deferred == "task" then
                    state = set[QFile.answerName(name)] and "done" or "pending"
                    if state == "pending" then pending = pending + 1 end
                elseif info.deferred == "answer" then state = "answer" end
                local addr = label .. "." .. r:gsub("/", ".")
                rows[#rows + 1] = QFile.csvLine({ addr, prefix .. r, k == "directory" and "dir" or "file",
                    k == "file" and (fs.size(p) or 0) or "", phi, info.lang or "", state })
                if k == "directory" and depth < 8 then walk(p, r, depth + 1) end
            end
        end
    end
    walk(level, nil, 0)
    local span = fs.read(join(level, "span.tsv")) or ""
    local doc = {
        label = label,
        header = { phi = phi, sealed = sealed and "yes" or "no", clock = clock or "", pending = pending },
        sections = {
            { type = "prompt", body = QFile.PROMPT:format(label, phi, sealed and "sealed, append-only" or "active, read-write") },
            { type = "csv", name = "index", body = table.concat(rows, "\n") },
            { type = "tsv", name = "span", body = span },
            { type = "latex", body = ("\\phi_{%d}\\;:\\;\\text{level %s},\\quad \\text{hops} = %d"):format(phi, label, phi + 1) },
        },
    }
    return QFile.write(doc), #rows - 1, pending
end

--- Writes level.q into every level (a generated file: rewritten each time, even when sealed).
-- levels: QFractal.levels(fs, root). Returns { [phi] = { entries, pending } }.
function QFile.refresh(fs, root, levels, clock)
    local out = {}
    for _, lv in ipairs(levels) do
        local text, entries, pending = QFile.levelText(fs, root, lv.phi, clock, lv.sealed)
        fs.write(join(lv.path, QFile.NAME), text)
        out[lv.phi] = { entries = entries, pending = pending }
    end
    return out
end

return QFile
