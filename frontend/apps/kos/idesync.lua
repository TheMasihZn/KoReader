-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
IntelliJ's settings on every device of a person (functions/ideSettings.function): how the editor behaves, keymaps, code styles,
colours, templates, tools. They become keys of the settings file settings/intellij.lua, and apps/kos/qsettings.lua carries that like
every other setting: over Q on Google Drive, over Wi-Fi or by rclone, newest wins, everything older stays in the journals.

    IdeSync.run(true) -- the user says: the settings of this device are the ones for all. Until one device did, nothing travels, because a
                    -- fresh IntelliJ would be the newest and win over the one that somebody arranged for years
    IdeSync.run()   -- looks at both sides once; plugins/qsettings.koplugin calls it before and after it takes settings of other devices
                    -> number of files written for IntelliJ; "running" when IntelliJ has to be closed first (it writes its own at the end)

What stays on its device: passwords and accounts, JDKs, window places, recent projects, statistics (IdeSync.travels), and the plugins
themselves. Projects lie in Q/Apps/IntelliJ/Projects and travel as files of Q.
Nothing is deleted: a file that is gone on one side comes back from the other.
]]
local IdeSync = { FILE = "intellij.lua", BASE = "q_intellij.lua", -- the second never travels (QSettings.LOCAL_FILES)
    MOST = 200 * 1024 }

local FOLDERS = { "options", "keymaps", "codestyles", "colors", "templates", "fileTemplates", "inspection", "quicklists", "tools", "postfixTemplates", "liveEditTemplates" }
local HOME = { "window", "recent", "jdk%.table", "statistic", "usage", "path%.macros", "trusted", "security", "credential", "password", "token", "account", "github", "gitlab", "github%-",
    "^options/other%.xml$", "updates", "runner%.layout", "dimension", "proxy", "webservers", "ssh", "server", "databas", "display", "^options/ide%.general%.local", "log%-categories", "early%-access",
    "marketplace", "licen", "vcs%-log", "certificates", "actionsummary", "features", "notification%-state", "projects?%.default" }
-- lines that hold a secret in a file that looks harmless
local SECRET = { "password=", "passwd=", "token=", "secret=", "api_?key", 'name="[^"]*password"', 'name="[^"]*token"', 'name="[^"]*secret"', "private key" }

--- Pure: does this file of IntelliJ's settings folder belong to the person, and not to the device?
function IdeSync.travels(path)
    if path == "disabled_plugins.txt" then return true end
    local folder = path:match("^([^/]+)/.")
    local known = false
    for _, f in ipairs(FOLDERS) do known = known or f == folder end
    if not known or path:find("%.%.") or path:find("[%c]") or path:find("~$") then return false end
    if folder == "options" and not path:find("%.xml$") then return false end
    local low = path:lower()
    for _, p in ipairs(HOME) do if low:find(p) then return false end end
    return true
end

--- Pure: is the text itself fit to travel?
function IdeSync.fit(text)
    if #text > IdeSync.MOST or text:find("%z") then return false end
    local low = text:lower()
    for _, p in ipairs(SECRET) do if low:find(p) then return false end end
    return true
end

--- Pure. disk, store, base: { path = text }; base is what both sides last agreed on. -> what to write for IntelliJ, what to give to the others
function IdeSync.plan(disk, store, base)
    local to_disk, to_store, lost = {}, {}, {}
    local all = {}
    for p in pairs(disk) do all[p] = true end
    for p in pairs(store) do all[p] = true end
    for p in pairs(all) do
        local d, s, b = disk[p], store[p], base[p]
        if d ~= s then
            if not s then
                if d ~= b then to_store[p] = d end -- else it was there when this device joined, and is its own
            elseif not d then to_disk[p] = s
            elseif s == b then to_store[p] = d -- changed here
            else -- changed elsewhere; or on both sides, or this device is new: what the others have counts, ours is kept in the journal
                to_disk[p] = s
                if d ~= b then lost[p] = d end
            end
        end
    end
    return to_disk, to_store, lost
end

---------------------------------------------------------------- files

local function lfs() return require("libs/libkoreader-lfs") end

local function read(path)
    local f = io.open(path, "rb")
    if not f then return end
    local s = f:read("*a")
    f:close()
    return s
end

--- IntelliJ's settings folder on this device: inside UniOS, or in Q when it was moved there. nil without IntelliJ.
function IdeSync.folder()
    if IdeSync._folder then return IdeSync._folder end
    local ok, android = pcall(require, "android")
    if not ok or type(android) ~= "table" or not android.dir then return end
    local best, at
    for _, dir in ipairs{ (android.dir:gsub("/files/?$", "")) .. "/app_apps/IntelliJ/Settings", require("apps/kos/qfractal").here() .. "/Apps/IntelliJ/Settings" } do
        local t = lfs().attributes(dir .. "/options", "modification")
        if t and (not at or t > at) then best, at = dir, t end
    end
    return best
end

--- A program of our own user with IntelliJ in its command line.
function IdeSync.running()
    if IdeSync._running ~= nil then return IdeSync._running end
    local ok, iter, state = pcall(lfs().dir, "/proc")
    if not ok then return true end -- not known: rather wait
    for name in iter, state do
        local text = name:find("^%d+$") and read("/proc/" .. name .. "/cmdline")
        if text and (text:find("com.intellij.idea.Main", 1, true) or text:find("/opt/idea/", 1, true)) then return true end
    end
    return false
end

local function files(root)
    local out = {}
    local function look(rel)
        local ok, iter, state = pcall(lfs().dir, root .. "/" .. rel)
        if not ok then return end
        for name in iter, state do
            if name ~= "." and name ~= ".." then
                local p = rel .. "/" .. name
                local mode = lfs().symlinkattributes(root .. "/" .. p, "mode")
                if mode == "directory" then look(p)
                elseif mode == "file" and IdeSync.travels(p) then
                    local text = read(root .. "/" .. p)
                    if text and IdeSync.fit(text) then out[p] = text end
                end
            end
        end
    end
    for _, f in ipairs(FOLDERS) do look(f) end
    local off = read(root .. "/disabled_plugins.txt")
    if off and IdeSync.fit(off) then out["disabled_plugins.txt"] = off end
    return out
end

local function write(path, text)
    require("util").makePath(path:match("^(.*)/"))
    local f = io.open(path .. ".unios", "wb")
    if not f then return false end
    local ok = f:write(text)
    return f:close() and ok and os.rename(path .. ".unios", path) and true or false
end

--- Do the devices share IntelliJ's settings yet, as far as this one knows?
function IdeSync.shared()
    local dir = require("datastorage"):getSettingsDir()
    local t = IdeSync._store or require("luasettings"):open(dir .. "/" .. IdeSync.FILE)
    return next(t.data) ~= nil
end

function IdeSync.run(first)
    if not G_reader_settings:nilOrTrue("q_settings_sync") then return 0 end
    local root = IdeSync.folder()
    if not root then return 0 end
    local dir = require("datastorage"):getSettingsDir()
    local LuaSettings = require("luasettings")
    local store = IdeSync._store or LuaSettings:open(dir .. "/" .. IdeSync.FILE)
    IdeSync._store = store -- one object: qsettings.lua changes it in place
    local base = LuaSettings:open(dir .. "/" .. IdeSync.BASE)
    local others = {}
    for p, text in pairs(store.data) do
        if type(p) == "string" and type(text) == "string" and IdeSync.travels(p) and IdeSync.fit(text) then others[p] = text end
    end
    if not first and not next(others) then return 0 end
    local disk = files(root)
    if not first and not next(base.data) then -- this device joins: it takes, and gives only what changes from now on
        for p, text in pairs(disk) do if not others[p] then base.data[p] = text end end
    end
    local to_disk, to_store, lost = IdeSync.plan(disk, others, base.data)
    local n, waits = 0, false
    if next(to_store) then
        for p, text in pairs(to_store) do store.data[p] = text end
        store:flush()
        for p, text in pairs(to_store) do base.data[p] = text end
    end
    if next(to_disk) then
        if IdeSync.running() then waits = true
        else
            -- what this device had goes into the journal before it is replaced
            if next(lost) then
                for p, text in pairs(lost) do store.data[p] = text end
                store:flush()
                for p in pairs(lost) do store.data[p] = to_disk[p] end
                store:flush()
            end
            for p, text in pairs(to_disk) do
                if write(root .. "/" .. p, text) then base.data[p], n = text, n + 1 end
            end
        end
    end
    for p, text in pairs(disk) do if others[p] == text then base.data[p] = text end end
    base:flush()
    return n, waits and "running" or nil
end

return IdeSync
