-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Paste to install: paste a whole reply from Claude (or any LLM) and every file in
it that is marked for UniOS is installed.

A file is marked by its first line:

    <!-- unios-file: entropyDice/index.html -->     (HTML)
    -- unios-file: notes.koplugin/main.lua          (Lua)
    // unios-file: entropyDice/app.js               (JS, CSS with /* … */)
    # unios-file: tools/thing.py                    (Python, shell, YAML)

Usually the file is inside a fenced code block (``` … ```); if the fences were
lost while copying, a file runs until the next marked line or the end.

Where it goes:
  * `name.koplugin/…`  → a KOReader app, installed like the App installer does
                         (staging folder first, the old version replaced only
                         after the new one is complete); runs after a restart.
  * anything else      → a web micro-app in Q/microapps/<name>/, shared to every
                         device through Q and served at http://127.0.0.1:8790/<name>/

Nothing from the paste is run while installing: files are only written.
]]

local PasteInstall = {}

local MARKER = "unios%-file:%s*([^%s>%*]+)"

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

--- Is this a path we accept? Only plain names, no "..", no absolute paths.
function PasteInstall.safePath(path)
    if type(path) ~= "string" or path == "" then return nil, "empty path" end
    path = path:gsub("\\", "/")
    if path:sub(1, 1) == "/" then return nil, "absolute path" end
    if path:find("..", 1, true) then return nil, "'..' in path" end
    if path:find("[^%w%._%-/]") then return nil, "unsafe character in path" end
    if not path:find("/", 1, true) then return nil, "path needs a folder: <app>/<file>" end
    if path:sub(-1) == "/" then return nil, "path is a folder" end
    return path
end

local function markerIn(line)
    local path = line:match(MARKER)
    if path then path = path:gsub("%-%->$", ""):gsub("%*/$", "") end
    return path
end

local function lines(text)
    local out = {}
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    for line in (text .. "\n"):gmatch("(.-)\n") do out[#out + 1] = line end
    return out
end

--- Finds every marked file in a pasted text.
-- @treturn table list of { path = "app/file", content = "…" } and a list of problems
function PasteInstall.parse(text)
    local files, problems = {}, {}
    local all = lines(tostring(text or ""))
    local function add(path, body)
        local safe, err = PasteInstall.safePath(path)
        if not safe then
            problems[#problems + 1] = path .. ": " .. err
            return
        end
        for _, f in ipairs(files) do
            if f.path == safe then f.content = body; return end   -- a later copy of the same file wins
        end
        files[#files + 1] = { path = safe, content = body }
    end

    -- 1. fenced code blocks whose first line carries the marker
    local i, fenced = 1, false
    while i <= #all do
        local fence = all[i]:match("^%s*(```+)") or all[i]:match("^%s*(~~~+)")
        if fence then
            local body, j = {}, i + 1
            while j <= #all and not all[j]:match("^%s*" .. fence:sub(1, 1):rep(#fence) .. "%s*$") do
                body[#body + 1] = all[j]
                j = j + 1
            end
            local path = body[1] and markerIn(body[1])
            if path then
                fenced = true
                add(path, table.concat(body, "\n") .. "\n")
            end
            i = j + 1
        else
            i = i + 1
        end
    end
    if fenced then return files, problems end

    -- 2. no fences: each marked line starts a file that runs to the next marked line
    local path, body = nil, {}
    for _, line in ipairs(all) do
        local found = markerIn(line)
        if found then
            if path then add(path, trim(table.concat(body, "\n")) .. "\n") end
            path, body = found, { line }
        elseif path then
            body[#body + 1] = line
        end
    end
    if path then add(path, trim(table.concat(body, "\n")) .. "\n") end
    return files, problems
end

--- Groups files into installable units: one KOReader app or one micro-app each.
function PasteInstall.group(files)
    local units, order = {}, {}
    for _, f in ipairs(files) do
        local top, rest = f.path:match("^([^/]+)/(.+)$")
        local kind = top:match("%.koplugin$") and "plugin" or "microapp"
        local unit = units[top]
        if not unit then
            unit = { name = top, kind = kind, files = {} }
            units[top] = unit
            order[#order + 1] = unit
        end
        unit.files[#unit.files + 1] = { rel = rest, content = f.content }
    end
    for _, unit in ipairs(order) do
        if unit.kind == "plugin" then
            local has_main = false
            for _, f in ipairs(unit.files) do if f.rel == "main.lua" then has_main = true end end
            unit.problem = not has_main and "no main.lua" or nil
        end
    end
    return order
end

local function ensureDir(lfs, path)
    local cur = path:sub(1, 1) == "/" and "" or "."
    for part in path:gmatch("[^/]+") do
        cur = cur .. "/" .. part
        if lfs.attributes(cur, "mode") ~= "directory" then lfs.mkdir(cur) end
    end
    return lfs.attributes(path, "mode") == "directory"
end

local function writeAll(lfs, dir, unit)
    for _, f in ipairs(unit.files) do
        local target = dir .. "/" .. f.rel
        ensureDir(lfs, target:match("^(.*)/[^/]+$"))
        local handle, err = io.open(target, "wb")
        if not handle then return false, tostring(err) end
        handle:write(f.content)
        handle:close()
    end
    return true
end

local function purge(lfs, path)
    local mode = lfs.attributes(path, "mode")
    if mode == "directory" then
        for entry in lfs.dir(path) do
            if entry ~= "." and entry ~= ".." then purge(lfs, path .. "/" .. entry) end
        end
        lfs.rmdir(path)
    elseif mode then
        os.remove(path)
    end
end

--- Installs one unit. dirs = { plugins = "<koreader>/plugins", microapps = "<Q>/microapps" }
function PasteInstall.install(unit, dirs, lfs)
    if unit.problem then return false, unit.problem end
    local base = unit.kind == "plugin" and dirs.plugins or dirs.microapps
    ensureDir(lfs, base)
    local dest = base .. "/" .. unit.name
    local staging, backup = dest .. ".installing", dest .. ".old"
    purge(lfs, staging)
    purge(lfs, backup)
    local ok, err = writeAll(lfs, staging, unit)
    if not ok then purge(lfs, staging); return false, err end
    if lfs.attributes(dest, "mode") then
        local moved, merr = os.rename(dest, backup)
        if not moved then purge(lfs, staging); return false, tostring(merr) end
    end
    local moved, merr = os.rename(staging, dest)
    if not moved then
        if lfs.attributes(backup, "mode") then os.rename(backup, dest) end
        purge(lfs, staging)
        return false, tostring(merr)
    end
    purge(lfs, backup)
    return true, dest
end

--- Lists the micro-apps in Q/microapps (folders with an index.html).
function PasteInstall.microApps(dir, lfs)
    local apps = {}
    if lfs.attributes(dir, "mode") == "directory" then
        for entry in lfs.dir(dir) do
            if entry ~= "." and entry ~= ".." and not entry:match("%.installing$") and not entry:match("%.old$")
                and lfs.attributes(dir .. "/" .. entry .. "/index.html", "mode") == "file" then
                apps[#apps + 1] = entry
            end
        end
    end
    table.sort(apps)
    return apps
end

return PasteInstall
