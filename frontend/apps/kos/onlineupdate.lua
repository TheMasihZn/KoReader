-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Online updates and "one file" packages.

A package is ONE zip: `package.json` + `files/<path>`, where <path> is relative to KOReader's own
folder (frontend/…, plugins/…, resources/…). Installing copies every file to its place; the files it
replaces are kept first in <data>/packages/backup/<name>-<id>/, so `rollback` puts them back.
The same format can carry a whole OS layer later: KOReader has the storage access to update it all.

Online: the newest package is in branch `kos-update` of the public fork TheMasihZn/koreader
(latest.json + the .kos file), else the asset of release tag `kos-update` (kosUpdate.yml).
]]

local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local OnlineUpdate = {
    REPO = "TheMasihZn/koreader",
    TAG = "kos-update",
    SETTINGS_KEY = "kos_package_installed", -- { name, id, time }
}

local function dataDir() return DataStorage:getDataDir() .. "/packages" end

local function mkdirs(path)
    local acc = path:sub(1, 1) == "/" and "" or "."
    for part in path:gmatch("[^/]+") do
        acc = acc .. "/" .. part
        lfs.mkdir(acc)
    end
end

--- GET with manual redirects (GitHub assets redirect to another host). Returns body or nil, err.
-- With `file`, the body is written there instead.
function OnlineUpdate.get(url, file)
    local https = require("ssl.https")
    local ltn12 = require("ltn12")
    local socketutil = require("socketutil")
    for _ = 1, 6 do
        local chunks = {}
        local fh = file and io.open(file .. ".part", "wb")
        socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
        local ok, code, headers = https.request{
            url = url,
            method = "GET",
            redirect = false,
            headers = { ["User-Agent"] = "kos-updater", ["Accept"] = "application/octet-stream, application/json" },
            sink = fh and ltn12.sink.file(fh) or ltn12.sink.table(chunks),
        }
        socketutil:reset_timeout()
        if not ok then return nil, tostring(code) end
        if code == 301 or code == 302 or code == 303 or code == 307 or code == 308 then
            url = headers.location or headers.Location
            if file then os.remove(file .. ".part") end
            if not url then return nil, "redirect without location" end
        elseif code == 200 then
            if file then
                os.remove(file)
                os.rename(file .. ".part", file)
                return file
            end
            return table.concat(chunks)
        else
            if file then os.remove(file .. ".part") end
            return nil, "HTTP " .. tostring(code)
        end
    end
    return nil, "too many redirects"
end

--- The newest online package: { id, name, url, notes } or nil, err.
-- First the channel branch (raw latest.json, always public), then the release.
function OnlineUpdate.latest()
    local raw = ("https://raw.githubusercontent.com/%s/%s/latest.json"):format(OnlineUpdate.REPO, OnlineUpdate.TAG)
    local jbody = OnlineUpdate.get(raw)
    if jbody then
        local ok, j = pcall(require("json").decode, jbody)
        if ok and type(j) == "table" and j.id and j.file then
            return { id = j.id, name = j.file, notes = j.notes or "",
                url = ("https://raw.githubusercontent.com/%s/%s/%s"):format(OnlineUpdate.REPO, OnlineUpdate.TAG, j.file) }
        end
    end
    local body, err = OnlineUpdate.get(("https://api.github.com/repos/%s/releases/tags/%s"):format(OnlineUpdate.REPO, OnlineUpdate.TAG))
    if not body then return nil, err end
    local ok, rel = pcall(require("json").decode, body)
    if not ok or type(rel) ~= "table" then return nil, "bad release data" end
    for _, a in ipairs(rel.assets or {}) do
        if tostring(a.name):match("%.zip$") then
            local id = tostring(a.name):match("_([0-9a-f]+)%.zip$") or tostring(a.updated_at)
            return { id = id, name = a.name, url = a.browser_download_url, notes = rel.body or "" }
        end
    end
    return nil, "no package in the release"
end

function OnlineUpdate.installed()
    return G_reader_settings:readSetting(OnlineUpdate.SETTINGS_KEY) or {}
end

--- True when this build already contains the commit the package was made from.
-- apps/kos/buildcommits.lua is written by the APK build: { [first 8 hex digits] = true }.
-- Without it (a build from elsewhere) nothing is known, so the answer is false.
function OnlineUpdate.isContained(id)
    local ok, commits = pcall(require, "apps/kos/buildcommits")
    if not ok or type(commits) ~= "table" then return false end
    return commits[tostring(id):sub(1, 8):lower()] == true
end

--- Installing a package this build already contains would put older files over newer ones.
function OnlineUpdate.isNew(pkg)
    return pkg and pkg.id ~= OnlineUpdate.installed().id and not OnlineUpdate.isContained(pkg.id)
end

--- Downloads pkg (from latest()) into <data>/packages/. Returns the zip path or nil, err.
function OnlineUpdate.download(pkg)
    mkdirs(dataDir())
    return OnlineUpdate.get(pkg.url, dataDir() .. "/" .. pkg.name)
end

--- Reads package.json and the file list. Returns { name, id, files = { {zip_path, path} } } or nil.
function OnlineUpdate.inspect(zip_file)
    local Archiver = require("ffi/archiver")
    local arc = Archiver.Reader:new()
    if not arc:open(zip_file) then return nil end
    local info = { files = {} }
    for entry in arc:iterate() do
        if entry.mode == "file" then
            local rel = entry.path:match("^files/(.+)$")
            if rel and not rel:match("%.%.") then
                table.insert(info.files, { zip_path = entry.path, path = rel })
            elseif entry.path == "package.json" then
                local tmp = dataDir() .. "/package.json.tmp"
                mkdirs(dataDir())
                if arc:extractToPath(entry.path, tmp) then
                    local f = io.open(tmp, "rb")
                    local ok, meta = pcall(require("json").decode, f and f:read("*a") or "")
                    if f then f:close() end
                    os.remove(tmp)
                    if ok and type(meta) == "table" then info.meta = meta end
                end
            end
        end
    end
    arc:close()
    if #info.files == 0 then return nil end
    local base = (zip_file:match("([^/]+)$") or zip_file):gsub("%.[Zz][Ii][Pp]$", "")
    info.name = info.meta and info.meta.name or base
    info.id = info.meta and info.meta.id or base
    return info
end

--- Copies the package's files into KOReader's folder, backing up what they replace.
-- Lua files are syntax-checked first: a broken file is skipped, never installed.
-- Returns installed count, skipped list; or nil, err.
function OnlineUpdate.install(zip_file, info)
    info = info or OnlineUpdate.inspect(zip_file)
    if not info then return nil, "not a package (no files/ inside)" end
    local Archiver = require("ffi/archiver")
    local arc = Archiver.Reader:new()
    if not arc:open(zip_file) then return nil, "cannot open the zip" end
    local root = lfs.currentdir()
    local backup = ("%s/backup/%s-%s"):format(dataDir(), info.name, info.id)
    local count, skipped, replaced = 0, {}, {}
    -- the shell-bridge gate: packages never replace it, and their files are remembered as theirs
    local Gate = require("apps/kos/privgate")
    local provenance = G_reader_settings:readSetting(Gate.PACKAGE_FILES_KEY) or {}
    local files = {}
    for _, f in ipairs(info.files) do
        if Gate.PROTECTED[f.path] then
            logger.warn("kos package: refused to replace protected file", f.path)
            table.insert(skipped, f.path)
        else
            table.insert(files, f)
        end
    end
    for _, f in ipairs(files) do
        local dest = root .. "/" .. f.path
        local tmp = dest .. ".kosnew"
        mkdirs(dest:match("^(.*)/[^/]+$"))
        if arc:extractToPath(f.zip_path, tmp) then
            local good = true
            if f.path:match("%.lua$") then
                local chunk, err = loadfile(tmp)
                if not chunk then good = false; logger.warn("kos package: skipped", f.path, err) end
            end
            if good then
                if lfs.attributes(dest, "mode") == "file" then
                    local b = backup .. "/" .. f.path
                    mkdirs(b:match("^(.*)/[^/]+$"))
                    os.remove(b)
                    os.rename(dest, b)
                    table.insert(replaced, f.path)
                end
                os.rename(tmp, dest)
                provenance[f.path] = info.name
                count = count + 1
            else
                os.remove(tmp)
                table.insert(skipped, f.path)
            end
        end
    end
    arc:close()
    -- kept after a rollback too: a file once from a package keeps asking (the safe side)
    G_reader_settings:saveSetting(Gate.PACKAGE_FILES_KEY, provenance)
    G_reader_settings:saveSetting(OnlineUpdate.SETTINGS_KEY, { name = info.name, id = info.id, time = os.time(), backup = backup })
    logger.info("kos package installed:", info.name, info.id, count, "files,", #replaced, "replaced")
    return count, skipped
end

--- Puts back the files the last package replaced. Returns the count or nil, err.
function OnlineUpdate.rollback()
    local last = OnlineUpdate.installed()
    if not last.backup or lfs.attributes(last.backup, "mode") ~= "directory" then return nil, "no backup" end
    local root = lfs.currentdir()
    local count = 0
    local function walk(dir, rel)
        for name in lfs.dir(dir) do
            if name ~= "." and name ~= ".." then
                local p, r = dir .. "/" .. name, rel == "" and name or rel .. "/" .. name
                if lfs.attributes(p, "mode") == "directory" then walk(p, r)
                else
                    os.remove(root .. "/" .. r)
                    os.rename(p, root .. "/" .. r)
                    count = count + 1
                end
            end
        end
    end
    walk(last.backup, "")
    G_reader_settings:delSetting(OnlineUpdate.SETTINGS_KEY)
    return count
end

return OnlineUpdate
