-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Our own file types from the inside: Files goes into a .record, .qap, .chat, .function … as if it were a folder.

    Packages.can(file)          is there something to go into?
    Packages.enter(file, ui)    shows it in the Files that `ui` is (or in Files); false when it can't be done this way
    Packages.origin(path)       for a path inside: the package's file, the path in it, the folder it is shown from
    Packages.leave(path)        for the folder just above a package: the package's own folder and file
    Packages.segments(path, split)   the parts of a path for the address row, without the place of the copy
    Packages.refuse(path)       true (and says so) when `path` is inside: nothing is changed there

Two kinds of file have an inside. A ZIP has its entries. A text of one of our types has the parts its format names: the
header and the body of a ---record, the sections of a .q, the four parts of a .function, the headings of a .prompt.
Either way the parts are written as real files into <data>/cache/inside/<number>/<name of the package>/, so opening,
searching, copying out and a package in a package work like anywhere else. The package itself is never written to.

The first part is plain Lua without a screen; cases: functions/lookInside.function, test: tests/kos/packagestest.lua.
]]

local Packages = {}

Packages.MAX_BYTES = 300 * 1024 * 1024 -- unpacked; more than this is only listed (apps/kos/openfile.lua)
Packages.MAX_FILES = 5000
Packages.MAX_TEXT = 8 * 1024 * 1024
Packages.KEEP = 8 -- copies of packages that stay in the cache, as long as they are MAX_BYTES together at most

---------------------------------------------------------------- pure

local function lines(text) return ((text:sub(-1) == "\n" or text == "") and text or text .. "\n"):gmatch("([^\n]*\n)") end
local function trim(s) return s:match("^%s*(.-)%s*$") end

--- Cuts before every line for which head(line) gives a name. Returns what stands before the first one, and { name, text }.
local function cut(text, head)
    local before, out, cur = {}, {}, nil
    for line in lines(text) do
        local name = head(line:gsub("\r?\n$", ""), cur ~= nil)
        if name then
            cur = { name = name, text = {} }
            out[#out + 1] = cur
        end
        local to = cur and cur.text or before
        to[#to + 1] = line
    end
    for _, s in ipairs(out) do s.text = table.concat(s.text) end
    return table.concat(before), out
end

--- "01 name.ext": the parts keep the order they have in the file.
local function numbered(sections, ext, before)
    local out = {}
    if trim(before) ~= "" then out[1] = { path = "00 start." .. ext, text = before } end
    local digits = #tostring(#sections) > 2 and "%0" .. #tostring(#sections) .. "d " or "%02d "
    for i, s in ipairs(sections) do
        local name = trim(s.name):gsub("[/\\]", "-")
        if #name > 60 then name = name:sub(1, 60):gsub("[\192-\255][\128-\191]*$", "") end -- no half letter at the end
        out[#out + 1] = { path = digits:format(i) .. name .. "." .. (s.ext or ext), text = s.text }
    end
    return out
end

--- By the highest level of Markdown headings that is there more than once.
local function headings(text)
    local fence
    local function at(level)
        fence = false
        return cut(text, function(line)
            if line:match("^%s*```") then fence = not fence end
            local marks, name = line:match("^(#+)%s+(.-)%s*#*$")
            return not fence and marks and #marks == level and name ~= "" and name or nil
        end)
    end
    for level = 1, 4 do
        local before, found = at(level)
        if #found > 1 then return numbered(found, "md", before) end
    end
end

--- By the keys at the start of a line, for YAML.
local function keys(text)
    local before, found = cut(text, function(line) return line:match("^([%a_][%w_%.%-]*):%s") or line:match("^([%a_][%w_%.%-]*):$") end)
    if #found > 1 then return numbered(found, "yaml", before) end
end

local SECTION_ENDS = { prompt = "md", md = "md", csv = "csv", tsv = "tsv", latex = "tex" }

-- How the text types of ours are cut. `type` is the one in the list of file types.
local CUTS = {}
function CUTS.qnote(text)
    if text:sub(1, 3) ~= "#!q" then return nil end
    local before, found = cut(text, function(line) return line:match("^@(%a[^@]*)$") end)
    for _, s in ipairs(found) do
        local kind, name = s.name:match("^(%S+)%s*(.*)$")
        s.name, s.ext = name ~= "" and name or kind, SECTION_ENDS[kind] or "txt"
        s.text = s.text:gsub("^[^\n]*\n", ""):gsub("^@@", "@"):gsub("\n@@", "\n@")
    end
    return numbered(found, "txt", before)
end
CUTS["function"] = function(text)
    local before, found = cut(text, function(line) return line:match("^=== (.+) ===$") end)
    if #found == 0 then return headings(text) end
    local out = {}
    if trim(before) ~= "" then out[1] = { path = "start.md", text = before } end
    for _, s in ipairs(found) do out[#out + 1] = { path = s.name, text = s.text:gsub("^[^\n]*\n", "") } end
    return out
end
function CUTS.formulas(text)
    local before, found = cut(text, function(line) return line:match("^#%s+(.-)%s*$") end)
    if #found > 0 then return numbered(found, "formulas", before) end
end
function CUTS.action(text)
    local before, found = cut(text, function(line) return line:match("^%s*{") and (line:match('"do"%s*:%s*"([^"]+)"') or line:match('"type"%s*:%s*"([^"]+)"') or "step") end)
    if #found > 0 then return numbered(found, "json", before) end
end
function CUTS.snapshot(text) return headings(text) or keys(text) end
CUTS.prompt = headings
CUTS.record = function(text) return headings(text) end
--- Lines of JSON about files: the tree of these files, each with the lines about it.
function CUTS.masterrecord(text)
    local out, at = {}, {}
    for line in lines(text) do
        local path = line:gsub("\\\\", "\1"):gsub('\\"', "\2"):match('"path"%s*:%s*"([^"]*)"')
        if path then
            path = path:gsub("\2", '"'):gsub("\1", "\\"):gsub("\\/", "/")
            if not at[path] then
                at[path] = { path = path:gsub("^/+", "") .. ".json", text = {} }
                out[#out + 1] = at[path]
            end
            table.insert(at[path].text, line)
        end
    end
    for _, p in ipairs(out) do p.text = table.concat(p.text) end
    return #out > 0 and #out <= Packages.MAX_FILES and out or nil
end

--- The parts of a text of the type `kind`: { { path, text } } in their order, or nil when it has no inside.
-- `ext` is the ending for a body that stays in one piece.
function Packages.parts(text, kind, ext)
    if text:find("%z") then return nil end
    local head, body
    if text:match("^%-%-%-record\r?\n") then
        local from = text:find("\n", 1, true) + 1
        local a, b = text:find("\n%-%-%-\r?\n", from - 1)
        if not a and text:find("\n%-%-%-\r?$", from - 1) then a, b = text:find("\n%-%-%-\r?$", from - 1) end
        if a then head, body = text:sub(from, a), text:sub(b + 1) end
    end
    local declared = head and ("\n" .. head):match('\ntype%s*:%s*"?([^"\r\n]-)"?%s*\r?\n')
    local how = CUTS[declared and declared:lower() or ""] or CUTS[kind]
    local found = how and how(body or text)
    if not head then return found end
    local out = { { path = "header.yaml", text = head } }
    if found then
        for _, p in ipairs(found) do out[#out + 1] = { path = "body/" .. p.path, text = p.text } end
    elseif body ~= "" then
        out[2] = { path = "body." .. (ext or "txt"), text = body }
    end
    return out
end

--- A name from a ZIP as a path that stays in its folder and that shared storage accepts; nil when nothing is left.
-- `seen` remembers the names given: Android's storage takes A and a for the same file.
function Packages.safe(path, seen)
    local out = {}
    for part in path:gsub("\\", "/"):gmatch("[^/]+") do
        part = part:gsub('[%c:*?"<>|]', "_")
        if part == ".." then return nil end
        if part ~= "." then out[#out + 1] = part end
    end
    if #out == 0 then return nil end
    local name = table.concat(out, "/")
    if seen then
        local base, ext = name:match("^(.*[^/])(%.[^./]*)$")
        local try, n = name, 1
        while seen[try:lower()] do
            n = n + 1
            try = (base or name) .. " (" .. n .. ")" .. (ext or "")
        end
        seen[try:lower()] = true
        name = try
    end
    return name
end

---------------------------------------------------------------- on the device

local function lfs() return require("libs/libkoreader-lfs") end

local function read(path, most)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read(most or "*a")
    f:close()
    return s
end

local function write(path, text)
    local f = io.open(path, "wb")
    if not f then return false end
    local ok = f:write(text)
    return f:close() and ok and true or false
end

local base
--- The folder of the copies, as Files writes it: without links.
local function place()
    if not base then
        local dir = require("datastorage"):getDataDir() .. "/cache/inside"
        require("util").makePath(dir)
        base = require("ffi/util").realpath(dir)
        if base then write(base .. "/.nomedia", "") end -- the pictures in a package are no pictures of the gallery
    end
    return base
end

local function isZip(file) return read(file, 4) == "PK\3\4" end

--- The parts of a file of ours that is a text, or nil.
local function textParts(file)
    local entry = require("apps/kos/filetypes").find(file)
    local kind = entry and entry.type
    if file:lower():match("%.snapshot%.md$") then kind = "snapshot" elseif file:lower():match("%.prompt%.md$") then kind = "prompt" end
    local head = read(file, 9)
    if not CUTS[kind] and head ~= "---record" then return nil end
    if (lfs().attributes(file, "size") or 0) > Packages.MAX_TEXT then return nil end
    return Packages.parts(read(file) or "", kind, entry and entry.like ~= "" and kind ~= "record" and entry.like or nil)
end

function Packages.can(file)
    if type(file) ~= "string" or lfs().attributes(file, "mode") ~= "file" then return false end
    return isZip(file) or textParts(file) ~= nil
end

local origins = {}
local function originOf(id)
    if origins[id] == nil then
        local s = read(place() .. "/" .. id .. "/.origin")
        origins[id] = s and s:match("^([^\n]+)\n") or false
    end
    return origins[id]
end

function Packages.origin(path)
    local dir = type(path) == "string" and place()
    if not dir or path:sub(1, #dir + 1) ~= dir .. "/" then return nil end
    local id, name, rest = path:sub(#dir + 2):match("^(%x+)/([^/]+)/?(.*)$")
    local file = id and originOf(id)
    if not file then return nil end
    return file, rest, dir .. "/" .. id .. "/" .. name
end

function Packages.leave(path)
    local dir = path and place()
    if dir and path == dir then return require("apps/filemanager/filemanagerutil").getHomeFolder() end -- its copy is gone
    local id = dir and path:sub(1, #dir + 1) == dir .. "/" and path:sub(#dir + 2):match("^(%x+)$")
    local file = id and originOf(id)
    if not file then return nil end
    return file:match("^(.*)/[^/]*$"), file
end

function Packages.segments(path, split)
    local file, rest, root = Packages.origin(path)
    if not file then return split(path) end
    local out = Packages.segments(file:match("^(.*)/[^/]*$"), split)
    out[#out + 1] = { text = file:match("[^/]*$"), path = root }
    for part in rest:gmatch("[^/]+") do
        root = root .. "/" .. part
        out[#out + 1] = { text = part, path = root }
    end
    return out
end

function Packages.refuse(path)
    local file = Packages.origin(path)
    if not file then return false end
    local _ = require("gettext")
    require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
        text = require("ffi/util").template(_("This is a look inside “%1”. Nothing is changed in it. Copy a file out to work on it."), file:match("[^/]*$")),
    })
    return true
end

--- The same number for the same path.
local function number(path)
    local a, b = 5381, 52711
    for i = 1, #path do
        a = (a * 33 + path:byte(i)) % 4294967296
        b = (b * 31 + path:byte(i)) % 4294967296
    end
    return ("%08x%08x"):format(a, b)
end

--- Makes room for `bytes` more: removes the oldest copies; never one that `file` lies in.
local function tidy(file, bytes)
    local dir, used = place(), {}
    while file do
        local _rest, root
        file, _rest, root = Packages.origin(file)
        if root then used[root:sub(#dir + 2):match("^%x+")] = true end
    end
    for view in pairs(require("apps/kos/filesview").open) do -- another window may stand in one
        local at = view.file_chooser and view.file_chooser.path
        while at do
            local _rest, root
            at, _rest, root = Packages.origin(at)
            if root then used[root:sub(#dir + 2):match("^%x+")] = true end
        end
    end
    local list = {}
    for id in lfs().dir(dir) do
        if id:match("^%x+$") and not used[id] then
            list[#list + 1] = { id = id, time = lfs().attributes(dir .. "/" .. id .. "/.origin", "modification") or 0,
                bytes = tonumber((read(dir .. "/" .. id .. "/.origin") or ""):match("(%d+)\n$")) or 0 }
        end
    end
    table.sort(list, function(a, b) return a.time > b.time end)
    for i, copy in ipairs(list) do
        bytes = bytes + copy.bytes
        if i >= Packages.KEEP or bytes > Packages.MAX_BYTES then
            origins[copy.id] = nil
            require("ffi/util").purgeDir(dir .. "/" .. copy.id)
        end
    end
end

local function unzip(file, root)
    local util = require("util")
    local arc = require("ffi/archiver").Reader:new()
    if not arc:open(file) then return false end
    local seen, ok, any = {}, true, false
    for e in arc:iterate() do
        local name = (e.mode == "file" or e.mode == "directory") and Packages.safe(e.path, e.mode == "file" and seen or nil)
        if name and e.mode == "directory" then
            util.makePath(root .. "/" .. name)
        elseif name then
            util.makePath((root .. "/" .. name):match("^(.*)/"))
            ok = arc:extractToPath(e.index, root .. "/" .. name) and ok
            any = true
        end
    end
    ok = ok and not arc.err
    arc:close()
    return ok and any
end

--- How many bytes the ZIP is unpacked; nil when it is too big for that.
local function unpacked(file)
    local arc = require("ffi/archiver").Reader:new()
    if not arc:open(file) then return nil end
    local bytes, files = 0, 0
    for e in arc:iterate() do
        bytes, files = bytes + (tonumber(e.size) or 0), files + 1
        if bytes > Packages.MAX_BYTES or files > Packages.MAX_FILES then break end
    end
    arc:close()
    return files > 0 and bytes <= Packages.MAX_BYTES and files <= Packages.MAX_FILES and bytes or nil
end

--- The folder that shows the inside of `file`, written when there is none for this state of it; nil when it can't be.
function Packages.folder(file)
    local dir = place()
    file = require("ffi/util").realpath(file)
    local attr = file and lfs().attributes(file)
    if not dir or not attr or attr.mode ~= "file" then return nil end
    local id = number(file)
    local home = dir .. "/" .. id
    local root = home .. "/" .. file:match("[^/]*$")
    local stamp = ("%s\n%d\n%d\n"):format(file, attr.size, attr.modification)
    if (read(home .. "/.origin") or ""):sub(1, #stamp) == stamp and lfs().attributes(root, "mode") == "directory" then return root end
    local parts, bytes
    if isZip(file) then
        bytes = unpacked(file)
        if not bytes then return nil end
    else
        parts = textParts(file)
        if not parts then return nil end
        bytes = attr.size
    end
    tidy(file, bytes)
    if lfs().attributes(home, "mode") then require("ffi/util").purgeDir(home) end
    require("util").makePath(root)
    local ok = true
    if parts then
        local seen = {}
        for _, p in ipairs(parts) do
            local name = Packages.safe(p.path, seen)
            if name then
                require("util").makePath((root .. "/" .. name):match("^(.*)/"))
                ok = write(root .. "/" .. name, p.text) and ok
            end
        end
    else
        ok = unzip(file, root)
    end
    -- last: a copy that was interrupted is made again
    if not ok or not write(home .. "/.origin", stamp .. ("%d\n"):format(bytes)) then
        require("ffi/util").purgeDir(home)
        return nil
    end
    origins[id] = file
    return root
end

function Packages.enter(file, ui, otherwise)
    local UIManager = require("ui/uimanager")
    local function go()
        local root = Packages.folder(file)
        if not root then return otherwise and otherwise() end
        if ui and ui.file_chooser then ui.file_chooser:changeToPath(root) else require("apps/kos/choosefile").show(root) end
    end
    if (lfs().attributes(file, "size") or 0) < 4 * 1024 * 1024 then return go() end
    local wait = require("ui/widget/infomessage"):new{ text = require("gettext")("Opening…") }
    UIManager:show(wait)
    UIManager:tickAfterNext(function()
        UIManager:close(wait)
        go()
    end)
end

return Packages
