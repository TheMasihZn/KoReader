-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Settings in Q: starts apps/kos/qsettings.lua once the Q root and this instance's id are known,
and pulls other Qs' setting changes on start, on resume and every 10 minutes.

The instance id must differ between two phones of the same model (two Folds), so it is
<model>-<app>-<random tag>; the tag lives in KOReader's own install folder (never in Q, never synced).
]]
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local QSettings = require("apps/kos/qsettings")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local PULL_EVERY = 10 * 60

local QSettingsPlugin = WidgetContainer:extend{
    name = "qsettings",
    is_doc_only = false,
}

local function qRoot() return require("apps/kos/qfractal").here() end

local TAG_FILE = "qsettings_instance.txt" -- relative to KOReader's working dir (app install, not Q)

local function instanceId()
    local f = io.open(TAG_FILE, "rb")
    local tag = f and f:read("*l")
    if f then f:close() end
    if not tag or not tag:match("^%w+$") then
        math.randomseed(os.time() + math.floor((os.clock() * 1e6) % 1e6))
        local chars = {}
        for i = 1, 6 do
            local n = math.random(0, 35)
            chars[i] = n < 10 and string.char(48 + n) or string.char(87 + n)
        end
        tag = table.concat(chars)
        f = io.open(TAG_FILE, "wb")
        if f then f:write(tag, "\n"); f:close() end
    end
    local app = DataStorage:getDataDir():match("([^/\\]+)[/\\]?$") or "koreader"
    return ((Device.model or "device") .. "-" .. app .. "-" .. tag):gsub("[^%w%.%-_]", "_")
end

function QSettingsPlugin:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    if not QSettings.started() then
        local ok, err = pcall(QSettings.start, qRoot(), instanceId(), logger)
        if not ok then logger.warn("QSettings: start failed", err) end
        self:finishUnify()
        UIManager:scheduleIn(30, function() self:pull(false) end)
    end
    self:schedule()
end

--- One KOReader: the big files (dictionaries, fonts) of the former second instance, in the background.
function QSettingsPlugin:finishUnify()
    local target = DataStorage:getDataDir()
    local ok, state = pcall(function() return require("koreaderunify").load(target) end)
    if not ok or #state.pending == 0 then return end
    local ffiUtil = require("ffi/util")
    UIManager:scheduleIn(20, function()
        local pid = ffiUtil.runInSubProcess(function()
            require("koreaderunify").finish(target, require("libs/libkoreader-lfs"))
        end)
        if not pid then return end
        local function reap()
            if not ffiUtil.isSubProcessDone(pid) then UIManager:scheduleIn(30, reap) end
        end
        UIManager:scheduleIn(30, reap)
    end)
end

function QSettingsPlugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("q_settings_pull", {
        category = "none", event = "QSettingsPull", title = _("Settings in Q: get changes from other Qs now"), general = true,
    })
end

function QSettingsPlugin:pull(verbose)
    local function ide() -- IntelliJ's settings are a settings file too (apps/kos/idesync.lua)
        local fine, err = pcall(function() return require("apps/kos/idesync").run() end)
        if not fine then logger.warn("QSettings: IntelliJ", err) end
    end
    ide()
    local ok, n = pcall(QSettings.applyRemote)
    ide()
    n = ok and n or 0
    if not ok then logger.warn("QSettings: pull failed", n) end
    if verbose or n > 0 then
        UIManager:show(InfoMessage:new{
            text = n > 0 and T(_("%1 setting(s) came from other Qs. Some take effect after a restart."), n)
                or _("Settings are up to date with every Q."),
            timeout = 3,
        })
    end
    return n
end

function QSettingsPlugin:onQSettingsPull()
    self:pull(true)
    return true
end

function QSettingsPlugin:schedule()
    if self.task then UIManager:unschedule(self.task) end
    self.task = function()
        self:pull(false)
        UIManager:scheduleIn(PULL_EVERY, self.task)
    end
    UIManager:scheduleIn(PULL_EVERY, self.task)
end

function QSettingsPlugin:onResume()
    self:pull(false)
end

function QSettingsPlugin:onCloseWidget()
    if self.task then UIManager:unschedule(self.task) end
end

function QSettingsPlugin:addToMainMenu(menu_items)
    menu_items.qsettings = {
        text = _("Settings in Q"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Save settings in Q and share them with every Q"),
                checked_func = function() return G_reader_settings:nilOrTrue("q_settings_sync") end,
                callback = function() G_reader_settings:flipNilOrTrue("q_settings_sync") end,
            },
            {
                text = _("Get changes from other Qs now"),
                callback = function() self:pull(true) end,
            },
            {
                text_func = function() return require("apps/kos/idesync").shared() and _("IntelliJ's settings are shared") or _("Share the IntelliJ settings of this device") end,
                enabled_func = function() local Ide = require("apps/kos/idesync") return Ide.folder() ~= nil and not Ide.shared() end,
                callback = function()
                    UIManager:show(require("ui/widget/confirmbox"):new{
                        text = _("Give the IntelliJ settings of this device to all your devices? Choose the device where IntelliJ is as you like it. Passwords, accounts and window places stay here."),
                        ok_text = _("Share"), ok_callback = function() require("apps/kos/idesync").run(true) self:pull(false) end,
                    })
                end,
            },
        },
    }
end

return QSettingsPlugin
