-- Run from the repository root: luajit tests/kos/ownpluginstest.lua
-- "Disable external plugins" leaves on what ships with UniOS (ALM and the others), and only turns off what lies in an extra folder.
package.path = "frontend/?.lua;" .. package.path
local checks, failed = 0, 0
local function check(ok, what) checks = checks + 1; if not ok then failed = failed + 1; print("FAIL " .. what) end end
local function stub(name, t) package.preload[name] = function() return t end end

local dirs = { ["plugins"] = { "alm.koplugin", "gestures.koplugin", "q.koplugin" }, ["/data/plugins/"] = { "alm.koplugin", "stranger.koplugin" } }
stub("libs/libkoreader-lfs", {
    dir = function(d) local i = 0; return function() i = i + 1; return dirs[d][i] end end,
    attributes = function() return "directory" end,
})
for _, name in ipairs{ "ui/widget/buttondialog", "ui/widget/confirmbox", "ui/widget/infomessage", "ui/uimanager", "ffi/util", "dbg" } do stub(name, {}) end
stub("logger", { info = function() end, warn = function() end, dbg = function() end, err = function() end })
stub("gettext", function(s) return s end)

local settings
G_reader_settings = {
    readSetting = function(_, k, default) if settings[k] == nil then return default end return settings[k] end,
    isTrue = function(_, k) return settings[k] == true end,
    nilOrFalse = function(_, k) return not settings[k] end,
}
local Loader = require("pluginloader")
local function off(s)
    settings = s
    settings.extra_plugin_paths = { "/data/plugins/" }
    local out = {}
    for _, p in ipairs(Loader:_discover()) do out[p.path] = p.disabled end
    return out
end

local d = off{ plugins_disable_external = true }
check(d["plugins/alm.koplugin"] == false, "ALM stays on")
check(d["plugins/q.koplugin"] == false, "UniOS's other programs stay on")
check(d["plugins/gestures.koplugin"] == false, "KOReader's own stay on")
check(d["/data/plugins//stranger.koplugin"] == true, "an external plugin is off")
check(d["/data/plugins//alm.koplugin"] == nil, "an old copy of ALM is not loaded")
d = off{ plugins_disabled = { alm = true } }
check(d["plugins/alm.koplugin"] == true and d["plugins/q.koplugin"] == false, "one switched off by hand stays off")

-- the plugin manager lets them be switched while the setting is on
settings = { plugins_disable_external = true }
Loader.all_plugins = {
    { name = "alm", fullname = "ALM", path = "plugins/alm.koplugin", enable = true },
    { name = "stranger", fullname = "Stranger", path = "/data/plugins//stranger.koplugin", enable = false },
}
local usable = {}
for _, group in ipairs(Loader:genPluginManagerSubItem()) do
    for _, item in ipairs(group.sub_item_table) do usable[item.text] = item.enabled_func() end
end
check(usable.ALM == true, "ALM can be switched in the plugin manager")
check(not usable.Stranger, "an external one can't")
print(("ownplugins: %d checks, %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
