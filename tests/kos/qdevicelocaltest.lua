-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Q/koreader: this device's settings, cache, history and logs never travel as files
local T = dofile("plugins/q.koplugin/qtree.lua")
for _, r in ipairs({ "koreader/settings.reader.lua", "koreader/settings.reader.lua.old", "koreader/settings/x.lua", "koreader/cache/a", "koreader/history.lua", "koreader/crash.log", "Koreader/Settings/y" }) do assert(T.isDeviceLocal(r), r) end
for _, r in ipairs({ "koreader/plugins/a.koplugin/main.lua", "koreader/fonts/x.ttf", "notes/koreader/settings.reader.lua", "koreader/settingsX.lua", "koreader" }) do assert(not T.isDeviceLocal(r), r) end
assert(T.isVolatileAppCache("koreader/cache/z") and T.isVolatileAppCache("apps/x/cache/y"))
print("device local ok")
