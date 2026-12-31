-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
QTsv: tiny tab-separated tables in Q (glossary, references). First line is the header; each row
is one line; a tab, newline or backslash inside a value is written as \t, \n or \\.
Append-only by design: QTsv.append adds a row (and the header when the file is new), nothing is
ever rewritten. Tested by tools/corridor/voicecompose_test.lua.
]]

local QTsv = {}

local function esc(v)
    v = tostring(v == nil and "" or v)
    return (v:gsub("\\", "\\\\"):gsub("\t", "\\t"):gsub("\r?\n", "\\n"))
end

local function unesc(v)
    return (v:gsub("\\(.)", function(c)
        if c == "t" then return "\t" elseif c == "n" then return "\n" end
        return c
    end))
end

local function split(line)
    local out = {}
    for field in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = unesc(field) end
    return out
end

--- Creates a folder and its parents (lfs when there is one, else the shell).
function QTsv.mkdirs(path)
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not ok then ok, lfs = pcall(require, "lfs") end
    if ok and lfs then
        local acc = path:sub(1, 1) == "/" and "" or nil
        for part in path:gmatch("[^/\\]+") do
            acc = acc and (acc .. "/" .. part) or part
            lfs.mkdir(acc)
        end
        return
    end
    if package.config:sub(1, 1) == "\\" then
        os.execute('mkdir "' .. path:gsub("/", "\\") .. '" 2>nul')
    else
        os.execute('mkdir -p "' .. path .. '" 2>/dev/null')
    end
end

--- Rows as tables keyed by the header names. Missing file: empty list and nil header.
function QTsv.read(path)
    local f = io.open(path, "rb")
    if not f then return {}, nil end
    local header, rows = nil, {}
    for line in f:lines() do
        line = line:gsub("\r$", "")
        if line:find("%S") and not line:match("^#") then
            if not header then
                header = split(line)
            else
                local cells, row = split(line), {}
                for i, name in ipairs(header) do row[name] = cells[i] or "" end
                rows[#rows + 1] = row
            end
        end
    end
    f:close()
    return rows, header
end

--- Creates the file with just the header when it does not exist. Returns true if created.
function QTsv.ensure(path, header)
    local f = io.open(path, "rb")
    if f then f:close(); return false end
    f = io.open(path, "wb")
    if not f then return false end
    local cells = {}
    for i, h in ipairs(header) do cells[i] = esc(h) end
    f:write(table.concat(cells, "\t"), "\n")
    f:close()
    return true
end

--- Appends one row (a table keyed by header names) to the file, creating it with `header`.
function QTsv.append(path, header, row)
    QTsv.ensure(path, header)
    local _, existing = QTsv.read(path)
    local cols = existing or header
    local cells = {}
    for i, name in ipairs(cols) do cells[i] = esc(row[name]) end
    local f = io.open(path, "ab")
    if not f then return false end
    f:write(table.concat(cells, "\t"), "\n")
    f:close()
    return true
end

return QTsv
