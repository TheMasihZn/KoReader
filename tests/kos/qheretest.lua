-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every program gets the same Q folder (QFractal.here): phone, Kindle, Q inside KOReader's folder, a chosen folder.
package.path = "frontend/?.lua;" .. package.path
local QFractal = require("apps/kos/qfractal")
local dirs, cwd, home, storage, data, chosen
package.preload["libs/libkoreader-lfs"] = function()
    return { attributes = function(p) return dirs[p] and "directory" or nil end, currentdir = function() return cwd end }
end
package.preload["datastorage"] = function() return { getDataDir = function() return data end } end
package.preload["device"] = function() return setmetatable({}, { __index = function(_, k) if k == "home_dir" then return home end end }) end
package.preload["android"] = function() return { getExternalStoragePath = function() return storage end } end
G_reader_settings = { readSetting = function(_, k) return k == "q_root" and chosen or nil end }
local function is(want, name)
    local got = QFractal.here()
    assert(got == want, name .. ": " .. tostring(got) .. ", not " .. want)
end
local ext = "/storage/emulated/0"
dirs, cwd, home, storage, data = { [ext .. "/Q"] = true }, "/data/x", ext, ext, "/sdcard/koreader"
is("/sdcard/Q", "phone")
dirs = {}
is("/sdcard/Q", "phone before the first start")
dirs = { ["/sdcard/koreader/Q"] = true }
is("/sdcard/koreader/Q", "phone, Q still inside KOReader's folder")
data = "/sdcard/Q/koreader"
is("/sdcard/Q", "phone, KOReader inside Q")
dirs, cwd, home, storage, data = { ["/mnt/us/Q"] = true }, "/mnt/us/koreader", "/mnt/us", nil, "."
is("/mnt/us/Q", "Kindle")
chosen = "/mnt/us/other"
is("/mnt/us/other", "chosen by the user")
print("Q folder: 6 cases ok")
