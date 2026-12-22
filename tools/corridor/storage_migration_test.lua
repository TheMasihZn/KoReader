-- Unit test for Item 4: one-time lossless storage-root migration into <storage>/Q/apps/<app>/
-- and QTree.isVolatileAppCache exclusion.

local DataStorage = dofile("datastorage.lua")
local QTree = dofile("plugins/q.koplugin/qtree.lua")

local checks, failures = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
    end
end

-- In-memory + real temp directory test via cmd / io adapter
local tmp_root = "D:/Q/.work/storage-mig-test"
os.execute('cmd /c if exist "D:\\Q\\.work\\storage-mig-test" rmdir /s /q "D:\\Q\\.work\\storage-mig-test"')
os.execute('cmd /c mkdir "D:\\Q\\.work\\storage-mig-test\\koreader\\settings"')
os.execute('cmd /c mkdir "D:\\Q\\.work\\storage-mig-test\\koreadersecondinstance\\plugins"')
os.execute('cmd /c mkdir "D:\\Q\\.work\\storage-mig-test\\APKintellij"')
os.execute('cmd /c mkdir "D:\\Q\\.work\\storage-mig-test\\DCIM"')

local function writeText(p, s)
    local f = assert(io.open(p, "wb"))
    f:write(s)
    f:close()
end
local function readText(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

writeText(tmp_root .. "/koreader/settings.reader.lua", "return { font = 22 }")
writeText(tmp_root .. "/koreadersecondinstance/plugins/demo.lua", "return true")
writeText(tmp_root .. "/APKintellij/image.tar", "ide-tar")
writeText(tmp_root .. "/cover.jpg", "cover-bytes")
writeText(tmp_root .. "/DCIM/photo.jpg", "untouched-photo")

-- Minimal Windows fs_mod implementing attributes/dir/mkdir/rmdir over real disk
local win_fs = {}
function win_fs.attributes(p, field)
    local f = io.open(p, "rb")
    if f then
        local sz = f:seek("end") or 0
        f:close()
        local attr = { mode = "file", size = sz, modification = 1000 }
        return field and attr[field] or attr
    end
    local wp = p:gsub("/", "\\")
    local code = os.execute('cmd /c if exist "' .. wp .. '\\*" (exit 0) else (exit 1)')
    if code == true or code == 0 then
        local attr = { mode = "directory", size = 0, modification = 1000 }
        return field and attr[field] or attr
    end
    return nil
end
function win_fs.mkdir(p)
    local wp = p:gsub("/", "\\")
    os.execute('cmd /c if not exist "' .. wp .. '" mkdir "' .. wp .. '"')
    return true
end
function win_fs.rmdir(p)
    local wp = p:gsub("/", "\\")
    os.execute('cmd /c rmdir "' .. wp .. '" 2>nul')
    return true
end
function win_fs.dir(p)
    local wp = p:gsub("/", "\\")
    local items = {}
    local pipe = io.popen('cmd /c dir /b "' .. wp .. '" 2>nul')
    if pipe then
        for line in pipe:lines() do
            items[#items + 1] = line:gsub("\r$", "")
        end
        pipe:close()
    end
    local idx = 0
    return function()
        idx = idx + 1
        return items[idx]
    end
end

local moved = DataStorage.migrateStorageRoot(tmp_root, win_fs)
check(#moved >= 4, "migrateStorageRoot moved legacy root folders + cover.jpg (count=" .. tostring(#moved) .. ")")
check(win_fs.attributes(tmp_root .. "/koreader") == nil, "legacy /koreader removed from storage root")
check(win_fs.attributes(tmp_root .. "/koreadersecondinstance") == nil, "legacy /koreadersecondinstance removed from storage root")
check(win_fs.attributes(tmp_root .. "/APKintellij") == nil, "legacy /APKintellij removed from storage root")
check(readText(tmp_root .. "/Q/apps/koreader/settings.reader.lua") == "return { font = 22 }", "koreader settings migrated intact under Q/apps/koreader/")
check(readText(tmp_root .. "/Q/apps/koreadersecondinstance/plugins/demo.lua") == "return true", "secondInstance plugins migrated intact under Q/apps/koreadersecondinstance/")
check(readText(tmp_root .. "/Q/apps/apkintellij/image.tar") == "ide-tar", "APKintellij migrated intact under Q/apps/apkintellij/")
check(readText(tmp_root .. "/Q/apps/koreader/cover.jpg") == "cover-bytes", "cover.jpg moved under Q/apps/koreader/")
check(readText(tmp_root .. "/DCIM/photo.jpg") == "untouched-photo", "Android DCIM folder untouched")
check(readText(tmp_root .. "/Q/.q/migrated-storage-root-v1") ~= nil, "migration marker receipt written to Q/.q/")

-- Second call is a fast no-op
local moved_again = DataStorage.migrateStorageRoot(tmp_root, win_fs)
check(#moved_again == 0, "second migrateStorageRoot call is a 0-move idempotent no-op")

-- QTree volatile app cache filter
check(QTree.isVolatileAppCache("apps/koreader/cache/page1.dat") == true, "QTree skips apps/*/cache/*")
check(QTree.isVolatileAppCache("apps/koreader/ota/update.tar") == true, "QTree skips apps/*/ota/*")
check(QTree.isVolatileAppCache("apps/koreader/settings.reader.lua") == false, "QTree keeps apps/*/settings.reader.lua entangled")
check(QTree.isVolatileAppCache("apps/koreader/plugins/my.koplugin/main.lua") == false, "QTree keeps apps/*/plugins/* entangled")

os.execute('cmd /c if exist "D:\\Q\\.work\\storage-mig-test" rmdir /s /q "D:\\Q\\.work\\storage-mig-test"')
print(string.format("storage_migration_test: %d checks, %d failures", checks, failures))
if failures > 0 then os.exit(1) end
