--[[--
Which program opens which type of file: ONE list for the whole system, read by UniOS (apps/kos/filehandlers.lua),
by "All apps" on Android and by the plugin in IntelliJ. A new type is a new line; no code changes.

    Q/.q/fileTypes.data.csv   the types UniOS brings (a copy of fileTypes.data.csv beside this file, written at start)
    Q/fileTypes.data.csv      the user's own lines; they win. "Always open with" writes here.

Both are CSV with the header  extensions,type,title,open,like,about  (columns are found by name, unknown ones are kept):
    extensions  without the first dot, separated by spaces; may hold a dot ("simulation.zip")
    type        what `type:` says in a ---record header; it finds the line for files with any extension
    open        what can open it, best first, separated by spaces:
                run (in a sandbox)  ide (IntelliJ)  apkproject (an .apk taken apart)  text (text editor)  document (the reader)  inside (Files goes into it: apps/kos/packages.lua)
                vlc (films and sounds)  android (another Android app)  app:<id> (a UniOS app)  program:<name> (a program of the user, Q/Apps/Claude/<name>)
    like        an extension with the same syntax, for colours and icons

The first part is pure Lua without any screen, so it can be tested and translated (functions/openFile.function).
]]
local FileTypes = {}

local unpack = unpack or table.unpack -- Lua 5.1 and later ones

FileTypes.NAME = "fileTypes.data.csv"
FileTypes.COLUMNS = { "extensions", "type", "title", "open", "like", "about" }

--- CSV (RFC 4180) -> list of rows of strings. Empty lines are skipped.
function FileTypes.csv(text)
    text = (text or ""):gsub("^\239\187\191", "")
    local rows, row, i, n = {}, {}, 1, #text
    while i <= n do
        local cell
        if text:sub(i, i) == '"' then
            local parts = {}
            i = i + 1
            while true do
                local q = text:find('"', i, true) or n + 1
                parts[#parts + 1] = text:sub(i, q - 1)
                i = q + 1
                if text:sub(i, i) ~= '"' then break end
                parts[#parts + 1] = '"'
                i = i + 1
            end
            cell = table.concat(parts)
        else
            local e = text:find("[,\r\n]", i) or n + 1
            cell = text:sub(i, e - 1)
            i = e
        end
        row[#row + 1] = cell
        local c = text:sub(i, i)
        if c == "," then
            i = i + 1
            if i > n then row[#row + 1] = "" end
        else -- end of the line (or something after a closing quote, which is dropped)
            i = (text:find("\n", i, true) or n) + 1
        end
        if c ~= "," or i > n then
            if #row > 1 or row[1] ~= "" then rows[#rows + 1] = row end
            row = {}
        end
    end
    return rows
end

local function quoted(s)
    s = s or ""
    if s:find('[",\r\n]') then return '"' .. s:gsub('"', '""') .. '"' end
    return s
end

local function toCsv(rows)
    local lines = {}
    for i, row in ipairs(rows) do
        local cells = {}
        for j, c in ipairs(row) do cells[j] = quoted(c) end
        lines[i] = table.concat(cells, ",")
    end
    return table.concat(lines, "\n") .. "\n"
end

local function words(s)
    local out = {}
    for w in (s or ""):gmatch("%S+") do out[#out + 1] = w end
    return out
end

local function columns(head)
    local at = {}
    for i, name in ipairs(head or {}) do
        name = name:lower():match("^%s*(.-)%s*$")
        at[name] = at[name] or i
    end
    return at
end

--- The text of one list -> { { extensions = {…}, type, title, open = {…}, like, about } }. Lines without an extension
-- and without a type are skipped.
function FileTypes.parse(text)
    local rows, out = FileTypes.csv(text), {}
    local at = columns(rows[1])
    if not at.extensions then return out end
    for i = 2, #rows do
        local function get(name)
            local s = at[name] and rows[i][at[name]] or ""
            return s:match("^%s*(.-)%s*$")
        end
        local t = { extensions = {}, type = get("type"):lower(), title = get("title"), open = words(get("open")), like = get("like"):lower(), about = get("about") }
        for _, e in ipairs(words(get("extensions"):lower())) do t.extensions[#t.extensions + 1] = e:gsub("^%.", "") end
        if #t.extensions > 0 or t.type ~= "" then out[#out + 1] = t end
    end
    return out
end

--- The lists, most important first -> { ext = { extension = entry }, type = { type = entry } }.
-- What a line leaves empty comes from the next list's line for the same extension (or, without extensions, type).
function FileTypes.merge(...)
    local index = { ext = {}, type = {} }
    local function put(map, key, t)
        local old = map[key]
        if not old then
            map[key] = { type = t.type, title = t.title, open = t.open, like = t.like, about = t.about }
            return
        end
        for _, k in ipairs({ "type", "title", "like", "about" }) do if old[k] == "" then old[k] = t[k] end end
        if #old.open == 0 then old.open = t.open end
    end
    for _, list in ipairs({ ... }) do
        local mine = { ext = {}, type = {} } -- in one list the first line of an extension or type counts
        for _, t in ipairs(list) do
            for _, e in ipairs(t.extensions) do
                if not mine.ext[e] then mine.ext[e] = true; put(index.ext, e, t) end
            end
            if t.type ~= "" and not mine.type[t.type] then mine.type[t.type] = true; put(index.type, t.type, t) end
        end
    end
    return index
end

--- The entry for a file name; `declared` is the `type:` of its ---record header, if it has one.
-- Returns the entry and the extension it was found by; nil when the type is not known.
function FileTypes.lookup(index, path, declared)
    local name = (path or ""):match("[^/]*$"):lower()
    declared = declared and declared:lower()
    if declared and index.type[declared] then return index.type[declared] end
    if declared and index.ext[declared] then return index.ext[declared], declared end
    local from = name:find(".", 2, true) -- a dot at the start is no extension
    while from do
        local ext = name:sub(from + 1)
        if index.ext[ext] then return index.ext[ext], ext end
        from = name:find(".", from + 1, true)
    end
end

--- The user's list with `action` as the first way to open `ext`; `entry` is what is known about the type now.
-- Other lines, columns and the other extensions of the same line stay.
function FileTypes.withDefault(text, ext, action, entry)
    ext = ext:lower()
    local rows = FileTypes.csv(text)
    local at = columns(rows[1])
    if not at.extensions then rows, at = { { unpack(FileTypes.COLUMNS) } }, columns(FileTypes.COLUMNS) end
    if not at.open then
        rows[1][#rows[1] + 1] = "open"
        at.open = #rows[1]
    end
    entry = entry or { type = "", title = "", like = "", about = "", open = {} }
    local open = { action }
    for _, a in ipairs(entry.open) do if a ~= action then open[#open + 1] = a end end
    local new = {}
    for i = 1, #rows[1] do new[i] = "" end
    for i = 2, #rows do
        local row = rows[i]
        local rest, found = {}, false
        for _, e in ipairs(words(row[at.extensions])) do
            if e:lower():gsub("^%.", "") == ext then found = true else rest[#rest + 1] = e end
        end
        if found then
            for j = 1, #rows[1] do row[j] = row[j] or "" end
            if #rest == 0 then
                row[at.open] = table.concat(open, " ")
                return toCsv(rows)
            end
            new = { unpack(row) }
            row[at.extensions] = table.concat(rest, " ")
            break
        end
    end
    new[at.extensions], new[at.open] = ext, table.concat(open, " ")
    for _, k in ipairs({ "type", "title", "like" }) do if at[k] and new[at[k]] == "" then new[at[k]] = entry[k] or "" end end
    table.insert(rows, 2, new)
    return toCsv(rows)
end

---------------------------------------------------------------- on the device

local function read(path)
    local f = path and io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

--- Never leaves half a file behind.
local function write(path, text)
    local f = io.open(path .. ".part", "wb")
    if not f then return false end
    local ok = f:write(text)
    ok = f:close() and ok
    if ok and os.rename(path .. ".part", path) then return true end
    os.remove(path .. ".part")
    return false
end

local function qRoot()
    local root = G_reader_settings and G_reader_settings:readSetting("q_root")
    return type(root) == "string" and root ~= "" and root or "/sdcard/Q"
end

function FileTypes.userFile() return qRoot() .. "/" .. FileTypes.NAME end

local shipped_text
local function shipped()
    if not shipped_text then
        local here = (debug.getinfo(1, "S").source:match("^@(.*/)") or "frontend/apps/kos/")
        shipped_text = read(here .. FileTypes.NAME) or ""
        -- The copy the other programs read.
        local lfs = require("libs/libkoreader-lfs")
        if lfs.attributes(qRoot(), "mode") == "directory" then
            local dir = qRoot() .. "/.q"
            if lfs.attributes(dir, "mode") ~= "directory" then lfs.mkdir(dir) end
            if read(dir .. "/" .. FileTypes.NAME) ~= shipped_text then write(dir .. "/" .. FileTypes.NAME, shipped_text) end
        end
    end
    return shipped_text
end

local cache = { looked = -1 }
--- The merged list now. A change in the user's file is seen within two seconds, without a restart.
function FileTypes.index()
    local now = os.time()
    if cache.index and now - cache.looked >= 0 and now - cache.looked < 2 then return cache.index end
    cache.looked = now
    local file = FileTypes.userFile()
    local attr = require("libs/libkoreader-lfs").attributes(file)
    local stamp = attr and (file .. ":" .. attr.modification .. ":" .. attr.size) or file
    if not cache.index or cache.stamp ~= stamp then
        cache.stamp = stamp
        cache.index = FileTypes.merge(FileTypes.parse(attr and read(file) or ""), FileTypes.parse(shipped()))
    end
    return cache.index
end

--- `type:` in the first lines of a file, or nil. Only a ---record header counts.
function FileTypes.declared(path)
    local f = path:find("/", 1, true) and io.open(path, "rb")
    if not f then return nil end
    local head = f:read(2048) or ""
    f:close()
    if head:sub(1, 9) ~= "---record" then return nil end
    for line in head:gmatch("[^\r\n]+") do
        if line == "---" then return nil end
        local t = line:match("^type%s*:%s*\"?([^\"]-)\"?%s*$")
        if t and t ~= "" then return t:lower() end
    end
end

--- Entry and extension of a file. A bare name is looked up without opening anything.
function FileTypes.find(path)
    local index = FileTypes.index()
    local entry, ext = FileTypes.lookup(index, path)
    if not entry or ext == "record" then
        local declared = FileTypes.declared(path)
        if declared and declared ~= ext then
            local by_type = FileTypes.lookup(index, path, declared)
            if by_type then return by_type end -- no extension: a default for this one file's ending would be wrong
        end
    end
    return entry, ext
end

--- Remembers `action` as the way to open files that end in `ext`.
function FileTypes.setDefault(ext, action)
    local file = FileTypes.userFile()
    local lfs = require("libs/libkoreader-lfs")
    local text = read(file)
    if not text and lfs.attributes(file, "mode") then return false end -- there, but unreadable: don't replace it
    if lfs.attributes(qRoot(), "mode") ~= "directory" then require("util").makePath(qRoot()) end
    local entry = FileTypes.index().ext[ext]
    local ok = write(file, FileTypes.withDefault(text or "", ext, action, entry))
    cache = { looked = -1 }
    return ok
end

return FileTypes
