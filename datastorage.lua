--- Used for getting the directory paths that KoReader uses.
-- @usage local DataStorage = require("datastorage")
-- @module datastorage

-- need low-level mechanism to detect android to avoid recursive dependency
local isAndroid, android = pcall(require, "android")
local ok_lfs, lfs = pcall(require, "libs/libkoreader-lfs")
if not ok_lfs then ok_lfs, lfs = pcall(require, "lfs") end
if not ok_lfs or type(lfs) ~= "table" then lfs = nil end

local DataStorage = {}

local data_dir
local full_data_dir

local function mkdirs(path, fs_mod)
    fs_mod = fs_mod or lfs
    if not fs_mod or type(path) ~= "string" or path == "" then return false end
    if fs_mod.attributes(path, "mode") == "directory" then return true end
    local prefix = path:match("^([A-Za-z]:)") or ""
    local rest = (prefix ~= "") and path:sub(#prefix + 1) or path
    local cur = (prefix ~= "") and prefix or (path:sub(1, 1) == "/" and "" or ".")
    for part in rest:gmatch("[^/\\]+") do
        cur = (cur == "" and ("/" .. part)) or (cur == "." and part) or (cur .. "/" .. part)
        if fs_mod.attributes(cur, "mode") ~= "directory" then
            fs_mod.mkdir(cur)
        end
    end
    return fs_mod.attributes(path, "mode") == "directory"
end

--- Where KOReader's data was before there was one KOReader, the most trusted first.
function DataStorage.formerDataDirs(ext_root)
    return {
        ext_root .. "/Q/apps/koreader",               -- the main KOReader's folder, moved there in December 2026
        ext_root .. "/Q/apps/koreadersecondinstance", -- UniOS until now
        ext_root .. "/koreadersecondinstance",        -- UniOS before that
    }
end

--- Gets the path where configuration/data is stored for KoReader.
-- @treturn string Directory path
function DataStorage:getDataDir()
    if data_dir then return data_dir end

    if os.getenv("KO_HOME") then
        data_dir = os.getenv("KO_HOME")
    elseif isAndroid then
        -- One KOReader, in Q (masih, 2026-12-31): apart from a plain KOReader installed beside UniOS, which has <storage>/koreader.
        -- What UniOS kept there until now is copied once (koreaderunify.lua); the old folder stays as it is and is not used any more.
        local ext_root = android.getExternalStoragePath()
        local plain = ext_root .. "/koreader"
        local q = ext_root .. "/Q"
        if lfs and lfs.attributes(q, "mode") ~= "directory" and lfs.attributes(plain .. "/Q", "mode") == "directory" then
            q = plain .. "/Q" -- the layout of 2026-12-21: this device has its Q there
        end
        data_dir = q .. "/koreader"
        -- What was gathered in the plain folder already holds the folders of the former second instances.
        local gathered = lfs and lfs.attributes(plain .. "/unified.lua", "mode") == "file"
        local former = gathered and {} or DataStorage.formerDataDirs(ext_root)
        table.insert(former, 1, plain)
        if lfs then
            local ok, state = pcall(function()
                return (require("koreaderunify").run(data_dir, former, lfs, { { "/sdcard", ext_root } }))
            end)
            if not ok then android.LOGW("One KOReader: " .. tostring(state)) end
            -- never a start without the user's settings: a full storage or the like means the old folder once more
            if not (ok and state.sources[plain]) and (lfs.attributes(plain .. "/settings.reader.lua", "mode")
                    or lfs.attributes(plain .. "/settings.reader.lua.old", "mode")) then
                data_dir = plain
            end
        end
    elseif os.getenv("UBUNTU_APPLICATION_ISOLATION") then
        local app_id = os.getenv("APP_ID")
        local package_name = app_id:match("^(.-)_")
        -- confined ubuntu app has write access to this dir
        data_dir = string.format("%s/%s", os.getenv("XDG_DATA_HOME"), package_name)
    elseif os.getenv("APPIMAGE") or os.getenv("FLATPAK") or os.getenv("KO_MULTIUSER") then
        if os.getenv("XDG_CONFIG_HOME") then
            data_dir = string.format("%s/%s", os.getenv("XDG_CONFIG_HOME"), "koreader")
            if lfs.attributes(os.getenv("XDG_CONFIG_HOME"), "mode") ~= "directory" then
                lfs.mkdir(os.getenv("XDG_CONFIG_HOME"))
            end
        else
            local user_rw = string.format("%s/%s", os.getenv("HOME"), jit.os == "OSX" and "Library/Application Support" or ".config")
            if lfs.attributes(user_rw, "mode") ~= "directory" then
                lfs.mkdir(user_rw)
            end
            data_dir = string.format("%s/%s", user_rw, "koreader")
        end
    else
        data_dir = "."
    end
    if lfs and lfs.attributes(data_dir, "mode") ~= "directory" then
        local ok = mkdirs(data_dir)
        if not ok then error("cannot create data_dir " .. tostring(data_dir)) end
    end

    return data_dir
end

--- (Deprecated) Gets the path where legacy/obsolete sidecar files are stored.
-- @treturn string Directory path
function DataStorage:getHistoryDir()
    return self:getDataDir() .. "/history"
end

--- Gets the path where @{luasettings} should be stored.
-- @treturn string Directory path
function DataStorage:getSettingsDir()
    return self:getDataDir() .. "/settings"
end

--- Gets the path where @{docsettings}
-- (sidecar files) should be stored although this directory isn't guaranteed to exist.
-- @treturn string Directory path
function DataStorage:getDocSettingsDir()
    return self:getDataDir() .. "/docsettings"
end

--- Gets the path where @{docsettings}
-- (sidecar files) should be stored although this directory isn't guaranteed to exist.
-- This is used instead of `DataStorage:getDocSettingsDir` when hashing is enabled.
-- @treturn string Directory path
function DataStorage:getDocSettingsHashDir()
    return self:getDataDir() .. "/hashdocsettings"
end

function DataStorage:getPatchesDir()
    return self:getDataDir() .. "/patches"
end

--- Gets the full configuration/data path.
-- @treturn string Directory path (e.g., /mnt/onboard/.adds/koreader)
function DataStorage:getFullDataDir()
    if full_data_dir then return full_data_dir end

    if string.sub(self:getDataDir(), 1, 1) == "/" then
        full_data_dir = self:getDataDir()
    elseif self:getDataDir() == "." then
        full_data_dir = lfs.currentdir()
    end

    return full_data_dir
end

local function initDataDir()
    local sub_data_dirs = {
        "cache",
        "clipboard",
        "data",
        "data/dict",
        "data/tessdata",
        -- "docsettings", -- created when needed
        -- "hashdocsettings", -- created when needed
        -- "history", -- legacy/obsolete sidecar files
        "ota",
        -- "patches", -- must be created manually by the interested user
        "plugins",
        "screenshots",
        "settings",
        "styletweaks",
    }
    local datadir = DataStorage:getDataDir()
    if not lfs then return end
    for _, dir in ipairs(sub_data_dirs) do
        local sub_data_dir = string.format("%s/%s", datadir, dir)
        if lfs.attributes(sub_data_dir, "mode") ~= "directory" then
            lfs.mkdir(sub_data_dir)
        end
    end
end

initDataDir()

return DataStorage
