--[[--
Q: the shared tree <storage root>/Q, identical on every device.

This plugin is the KOReader side of Q:
  * creates Q and Q/.q on first run (raw storage: /sdcard/Q on Android)
  * publishes this instance: Q/.q/sessions/<instanceId>/{manifest.tsv,presence.json}
    on start, on resume and every 15 minutes (only rewrites what changed)
  * shows the entanglement state of every path across all instances
  * opens Q in the file browser

Moving bytes between devices is the transport's job (tools/q: rclone bisync with
Google Drive, from Termux on the phone and from Windows/Linux on a PC). Q never
deletes anything itself.
]]

local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local PathChooser = require("ui/widget/pathchooser")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local md5 = require("ffi/sha2").md5
local util = require("util")
local _ = require("gettext")

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "plugins/q.koplugin"
local QTree = dofile(plugin_dir .. "/qtree.lua")

local PUBLISH_INTERVAL = 15 * 60 -- seconds
local CHUNK = 64 * 1024

-- file system adapter for QTree (lfs + streaming md5)
local fs = {}

function fs.walk(root, cb)
    local function scan(dir, prefix)
        local ok, iter, dir_obj = pcall(lfs.dir, dir)
        if not ok then return end
        for name in iter, dir_obj do
            if name ~= "." and name ~= ".." then
                local path = dir .. "/" .. name
                local rel = prefix and (prefix .. "/" .. name) or name
                -- symlinkattributes: do not follow links (no loops, no double counting)
                local attr = (lfs.symlinkattributes or lfs.attributes)(path)
                if attr and attr.mode == "directory" then
                    if not QTree.isMeta(rel) and not QTree.isSdr(rel) then scan(path, rel) end
                elseif attr and attr.mode == "file" then
                    if not QTree.isSdr(rel) then cb(rel, attr.size, attr.modification) end
                end
            end
        end
    end
    scan(root, nil)
end

function fs.md5(path)
    local f = io.open(path, "rb")
    if not f then return end
    local update = md5()
    while true do
        local chunk = f:read(CHUNK)
        if not chunk then break end
        update(chunk)
    end
    f:close()
    return update()
end

local function md5string(s)
    local update = md5()
    update(s)
    return update()
end

local Q = WidgetContainer:extend{
    name = "q",
    is_doc_only = false,
}

function Q:init()
    self.root = self:defaultRoot()
    self.ui.menu:registerToMainMenu(self)
    self.publish_task = function() self:publish(); self:schedule() end
    self:schedule(10) -- let start-up finish first
end

function Q:defaultRoot()
    local root = G_reader_settings:readSetting("q_root")
    if not root then
        local home = Device.home_dir or (Device:isAndroid() and require("android").getExternalStoragePath()) or "."
        root = home .. "/Q"
    end
    return root
end

function Q:instanceId()
    local id = G_reader_settings:readSetting("q_instance_id")
    if id then return id end
    local device = Device.model or "device"
    local app = (DataStorage:getDataDir():match("([^/]+)/?$") or "koreader")
    return QTree.instanceId(device, app)
end

function Q:schedule(seconds)
    UIManager:unschedule(self.publish_task)
    UIManager:scheduleIn(seconds or PUBLISH_INTERVAL, self.publish_task)
end

-- Nothing runs hidden: publishing only happens while KOReader is on screen.
function Q:stop() UIManager:unschedule(self.publish_task) end
function Q:onResume() self:schedule(5) end
Q.onSuspend = Q.stop
Q.onRequestSuspend = Q.stop
Q.onCloseWidget = Q.stop

function Q:sessionDir(id)
    return self.root .. "/" .. QTree.META_DIR .. "/sessions/" .. (id or self:instanceId())
end

--- Writes a file only when its content changed (keeps the transport quiet).
local function writeIfChanged(path, data)
    if util.readFromFile(path, "rb") == data then return false end
    return util.writeToFile(data, path, true)
end

--- Seeds Q/.q/bin with the transport scripts carried inside the APK, so a new
-- device needs nothing but this app: `bash /sdcard/Q/.q/bin/q-sync.sh setup` in Termux.
function Q:seedTransport()
    local bin = self.root .. "/" .. QTree.META_DIR .. "/bin"
    if not util.makePath(bin) then return end
    for _, name in ipairs({ "q-sync.sh", "q-sync.ps1" }) do
        local data = util.readFromFile(plugin_dir .. "/transport/" .. name, "rb")
        if data then writeIfChanged(bin .. "/" .. name, data) end
    end
end

--- Scans Q and publishes manifest + presence. Returns manifest, stats or nil, error.
function Q:publish()
    local ok, err = util.makePath(self:sessionDir())
    if not ok then
        logger.warn("Q: cannot create", self:sessionDir(), err)
        return nil, err
    end
    self:seedTransport()
    local cache_settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/q_hashcache.lua")
    local cache = cache_settings:readSetting("files", {})
    local t0 = os.time()
    local manifest, stats = QTree.scan(fs, self.root, cache)
    cache_settings:saveSetting("files", cache)
    cache_settings:flush()
    local dir = self:sessionDir()
    writeIfChanged(dir .. "/manifest.tsv", QTree.serialize(manifest))
    local version = require("version"):getCurrentRevision()
    writeIfChanged(dir .. "/presence.json", QTree.presence{
        instanceId = self:instanceId(),
        device = Device.model or "unknown",
        app = DataStorage:getDataDir(),
        version = version or "unknown",
        fingerprint = QTree.fingerprint(manifest, md5string),
        files = stats.files,
        bytes = stats.bytes,
        -- day resolution: presence does not churn the transport every 15 minutes
        lastSeenDay = os.date("!%Y-%m-%d"),
    })
    logger.info("Q: published", stats.files, "files,", stats.hashed, "hashed in", os.time() - t0, "s")
    return manifest, stats
end

function Q:readAllManifests()
    local manifests = {}
    local sessions = self.root .. "/" .. QTree.META_DIR .. "/sessions"
    local ok, iter, dir_obj = pcall(lfs.dir, sessions)
    if not ok then return manifests end
    for id in iter, dir_obj do
        if id ~= "." and id ~= ".." then
            local text = util.readFromFile(sessions .. "/" .. id .. "/manifest.tsv", "rb")
            if text then manifests[id] = QTree.parse(text) end
        end
    end
    return manifests
end

function Q:showStatus()
    local manifest, stats = self:publish()
    if not manifest then
        UIManager:show(InfoMessage:new{ text = _("Q is not writable: ") .. tostring(stats) })
        return
    end
    local state = QTree.entangle(self:readAllManifests())
    local text = ("Q: %s\nthis instance: %s (%d files, %.1f MB)\n\n"):format(
        self.root, self:instanceId(), stats.files, stats.bytes / 1048576) .. QTree.report(state)
    UIManager:show(TextViewer:new{ title = _("Q entanglement"), text = text, text_type = "code" })
end

function Q:openInFileBrowser()
    util.makePath(self.root)
    local FileManager = require("apps/filemanager/filemanager")
    if self.ui.file_chooser then
        self.ui.file_chooser:changeToPath(self.root)
    elseif FileManager.instance then
        FileManager.instance:reinit(self.root)
    else
        self.ui:onClose()
        FileManager:showFiles(self.root)
    end
end

function Q:chooseRoot()
    UIManager:show(PathChooser:new{
        select_directory = true,
        select_file = false,
        path = self.root:match("^(.*)/[^/]*$") or "/",
        onConfirm = function(path)
            G_reader_settings:saveSetting("q_root", path)
            self.root = path
            self:schedule(1)
        end,
    })
end

function Q:editInstanceId()
    local dialog
    dialog = InputDialog:new{
        title = _("Instance name"),
        input = self:instanceId(),
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Default"), callback = function()
                G_reader_settings:delSetting("q_instance_id")
                UIManager:close(dialog)
            end },
            { text = _("Save"), is_enter_default = true, callback = function()
                local id = QTree.instanceId(dialog:getInputText(), ""):gsub("%-$", "")
                G_reader_settings:saveSetting("q_instance_id", id)
                UIManager:close(dialog)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Q:addToMainMenu(menu_items)
    menu_items.q_tree = {
        text = _("Q"),
        sorting_hint = "tools",
        sub_item_table = {
            { text = _("Open Q"), callback = function() self:openInFileBrowser() end },
            { text = _("Entanglement status"), callback = function() self:showStatus() end },
            { text = _("Publish now"), callback = function()
                local _m, stats = self:publish()
                UIManager:show(InfoMessage:new{
                    text = stats and ("%d files published."):format(stats.files) or _("Publish failed."),
                    timeout = 3,
                })
            end },
            {
                text_func = function() return _("Q folder: ") .. self.root end,
                keep_menu_open = true,
                callback = function() self:chooseRoot() end,
            },
            {
                text_func = function() return _("Instance: ") .. self:instanceId() end,
                keep_menu_open = true,
                callback = function() self:editInstanceId() end,
            },
        },
    }
end

return Q
