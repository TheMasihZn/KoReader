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

local function copyFileLossless(src, dst, fs_mod)
    local inf = io.open(src, "rb")
    if not inf then return false end
    mkdirs(dst:match("^(.*)/[^/]+$") or ".", fs_mod)
    local outf = io.open(dst, "wb")
    if not outf then inf:close(); return false end
    while true do
        local chunk = inf:read(65536)
        if not chunk then break end
        outf:write(chunk)
    end
    inf:close()
    outf:close()
    return true
end

local function moveOrMergeTree(src, dst, fs_mod)
    fs_mod = fs_mod or lfs
    if not fs_mod then return false end
    local src_attr = fs_mod.attributes(src)
    if not src_attr then return true end
    local dst_attr = fs_mod.attributes(dst)
    if not dst_attr then
        mkdirs(dst:match("^(.*)/[^/]+$") or ".", fs_mod)
        if os.rename(src, dst) then return true end
    end
    if src_attr.mode == "directory" then
        mkdirs(dst, fs_mod)
        local empty = true
        for entry in fs_mod.dir(src) do
            if entry ~= "." and entry ~= ".." then
                if not moveOrMergeTree(src .. "/" .. entry, dst .. "/" .. entry, fs_mod) then
                    empty = false
                end
            end
        end
        if empty and fs_mod.rmdir then
            fs_mod.rmdir(src)
        end
        return fs_mod.attributes(src) == nil
    else
        if not dst_attr then
            if copyFileLossless(src, dst, fs_mod) then
                os.remove(src)
                return true
            end
            return false
        end
        -- Destination exists: preserve non-identical bytes in a backup file (zero data loss)
        if src_attr.size == dst_attr.size then
            if (src_attr.modification or 0) > (dst_attr.modification or 0) then
                copyFileLossless(src, dst, fs_mod)
            end
            os.remove(src)
            return true
        else
            local bak = string.format("%s.migrated-%d.bak", dst, tonumber(src_attr.modification) or 0)
            if os.rename(src, bak) or copyFileLossless(src, bak, fs_mod) then
                os.remove(src)
                return true
            end
            return false
        end
    end
end

--- One-time lossless migration of legacy storage-root folders (`koreader`, `koreadersecondinstance`,
-- `unios`, `APKintellij`, `Q/Apps`) into `<ext_root>/Q/apps/<app>/` so nothing pollutes `<ext_root>/`.
function DataStorage.migrateStorageRoot(ext_root, fs_mod)
    fs_mod = fs_mod or lfs
    if not fs_mod or type(ext_root) ~= "string" or ext_root == "" then return {} end
    ext_root = ext_root:gsub("[/\\]+$", "")
    if fs_mod.attributes(ext_root, "mode") ~= "directory" then return {} end

    local marker = ext_root .. "/Q/.q/migrated-storage-root-v1"
    local legacy_dirs = {
        { "koreader",               "koreader" },
        { "koreadersecondinstance", "koreadersecondinstance" },
        { "unios",                  "unios" },
        { "APKintellij",            "apkintellij" },
    }
    local legacy_files = {
        { "koreader-os-apps.zip", "Q/apps/koreader-os-apps.zip" },
        { "suspend_others.jpg",   "Q/apps/koreader/suspend_others.jpg" },
        { "cover.jpg",            "Q/apps/koreader/cover.jpg" },
    }

    local any_present = false
    for _i, pair in ipairs(legacy_dirs) do
        if fs_mod.attributes(ext_root .. "/" .. pair[1]) then any_present = true; break end
    end
    if not any_present then
        for _i, pair in ipairs(legacy_files) do
            if fs_mod.attributes(ext_root .. "/" .. pair[1], "mode") == "file" then any_present = true; break end
        end
    end
    -- Case-sensitive Linux/Android check for legacy Q/Apps vs Q/apps
    local cap_apps = ext_root .. "/Q/Apps"
    local low_apps = ext_root .. "/Q/apps"
    local has_cap_apps = false
    local cap_attr = fs_mod.attributes(cap_apps)
    local low_attr = fs_mod.attributes(low_apps)
    if cap_attr and cap_attr.mode == "directory" then
        -- On case-insensitive Windows, ino/dev or probe file matches; only migrate when distinct
        if not low_attr or (cap_attr.ino and low_attr.ino and cap_attr.ino ~= low_attr.ino and cap_attr.ino ~= 0) then
            has_cap_apps = true
            any_present = true
        end
    end

    if fs_mod.attributes(marker, "mode") == "file" and not any_present then
        return {}
    end

    mkdirs(low_apps, fs_mod)
    local moved = {}
    for _i, pair in ipairs(legacy_dirs) do
        local src = ext_root .. "/" .. pair[1]
        if fs_mod.attributes(src) then
            local dst = low_apps .. "/" .. pair[2]
            if moveOrMergeTree(src, dst, fs_mod) then
                moved[#moved + 1] = pair[1] .. " -> Q/apps/" .. pair[2]
            end
        end
    end
    if has_cap_apps then
        if moveOrMergeTree(cap_apps, low_apps, fs_mod) then
            moved[#moved + 1] = "Q/Apps -> Q/apps"
        end
    end
    for _i, pair in ipairs(legacy_files) do
        local src = ext_root .. "/" .. pair[1]
        if fs_mod.attributes(src, "mode") == "file" then
            if moveOrMergeTree(src, ext_root .. "/" .. pair[2], fs_mod) then
                moved[#moved + 1] = pair[1] .. " -> " .. pair[2]
            end
        end
    end

    mkdirs(ext_root .. "/Q/.q", fs_mod)
    local mf = io.open(marker, "a")
    if mf then
        local ts = os.date("%Y-%m-%d %H:%M:%S")
        if #moved == 0 then
            mf:write(ts .. "  clean\n")
        else
            for _i, line in ipairs(moved) do
                mf:write(ts .. "  " .. line .. "\n")
            end
        end
        mf:close()
    end
    return moved
end

--- Gets the path where configuration/data is stored for KoReader.
-- @treturn string Directory path
function DataStorage:getDataDir()
    if data_dir then return data_dir end

    if os.getenv("KO_HOME") then
        data_dir = os.getenv("KO_HOME")
    elseif isAndroid then
        -- Every KOReader / UniOS instance lives under <storage>/Q/apps/<app> (zero storage-root pollution).
        local ext_root = android.getExternalStoragePath()
        -- Storage-root migration is OFF until reviewed (2026-12-16): on /sdcard, which ignores letter case, the
        -- app side's Q/Apps -> Q/apps step deleted every file under Q/apps. Turn on with KO_MIGRATE_STORAGE_ROOT=1.
        if os.getenv("KO_MIGRATE_STORAGE_ROOT") == "1" then pcall(DataStorage.migrateStorageRoot, ext_root) end
        local name = android.prop and android.prop.name
        if type(name) ~= "string" or name == "" then
            local ok, n = pcall(android.getName)
            name = ok and n or nil
        end
        name = type(name) == "string" and (name:lower():gsub("[^%w%._%-]", "")) or ""
        data_dir = ext_root .. "/Q/apps/" .. (name ~= "" and name or "koreader")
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
