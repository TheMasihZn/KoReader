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
local Dispatcher = require("dispatcher")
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

-- Active ASAP watch interval while KOReader is on screen (mtime+size cache makes unchanged
-- scans cost <5ms, so newly added files are detected, appended, and synced ASAP).
local PUBLISH_INTERVAL = 30 -- seconds
local SYNC_COOLDOWN = 15 -- minimum seconds between automatic async Drive dispatches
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
                    if not QTree.isMeta(rel) and not QTree.isSdr(rel) and not QTree.isVolatileAppCache(rel) then scan(path, rel) end
                elseif attr and attr.mode == "file" then
                    if not QTree.isSdr(rel) and not QTree.isVolatileAppCache(rel) then cb(rel, attr.size, attr.modification) end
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
    self._last_sync_ts = 0
    self._startup_synced = false
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    self.publish_task = function()
        local _m, _s, delta = self:publish()
        -- Share and download ASAP: trigger async Drive upload+pull on startup or any file change
        if self:syncAsap() and (delta ~= nil or not self._startup_synced) then
            self._startup_synced = true
            self:triggerAsapTransport()
        end
        self:schedule()
    end
    self:schedule(2) -- start sharing & downloading ASAP after launch
end

function Q:onDispatcherRegisterActions()
    Dispatcher:registerAction("q_sync_now", {
        category = "none", event = "QSyncNow", title = _("Sync Q with Google Drive"), general = true,
    })
    Dispatcher:registerAction("q_check_updates", {
        category = "none", event = "QCheckUpdates", title = _("Check Q update status"), general = true,
    })
end

function Q:onQSyncNow()
    self:syncNow()
    return true
end

function Q:onQCheckUpdates()
    self:checkUpdates()
    return true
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

--- Publishing every 15 minutes can be switched off (Quick settings "Q sync", or the Q menu):
-- setting q_publish, on unless set to false.
function Q:publishing()
    return G_reader_settings:nilOrTrue("q_publish")
end

--- ASAP auto-sync: share local changes and download remote files immediately (default ON).
function Q:syncAsap()
    return G_reader_settings:nilOrTrue("q_sync_asap")
end

function Q:triggerAsapTransport()
    local now = os.time()
    if now - (self._last_sync_ts or 0) < SYNC_COOLDOWN then return false end
    self._last_sync_ts = now
    return self:dispatchAsyncTransport() ~= nil
end

function Q:schedule(seconds)
    UIManager:unschedule(self.publish_task)
    if not self:publishing() then return end
    UIManager:scheduleIn(seconds or PUBLISH_INTERVAL, self.publish_task)
end

-- Sent by the Q sync tile after it changed q_publish.
function Q:onKosQPublishChanged()
    if self:publishing() then self:schedule(1) else self:stop() end
end

-- Nothing runs hidden: publishing only happens while KOReader is on screen.
function Q:stop() UIManager:unschedule(self.publish_task) end
function Q:onResume()
    self._startup_synced = false -- re-check Drive for remote updates ASAP on resume
    self:schedule(1)
end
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

--- Appends `data` to `path` (creating it if needed). Lossless append-only helper.
local function appendFile(path, data)
    local f, err = io.open(path, "ab")
    if not f then return false, err end
    f:write(data)
    f:close()
    return true
end

function Q:cursorPath()
    return DataStorage:getSettingsDir() .. "/q_cursor.txt"
end

function Q:readLocalCursor()
    local raw = util.readFromFile(self:cursorPath(), "rb")
    return tonumber(raw and raw:match("%d+")) or 0
end

function Q:saveLocalCursor(seq)
    util.writeToFile(tostring(seq) .. "\n", self:cursorPath(), true)
end

--- Seeds Q/.q/bin with the transport scripts carried inside the APK, so a new
-- device needs nothing but this app: `bash /sdcard/Q/.q/bin/q-sync.sh setup` in Termux.
function Q:seedTransport()
    local bin = self.root .. "/" .. QTree.META_DIR .. "/bin"
    if not util.makePath(bin) then return end
    for _i, name in ipairs({ "q-sync.sh", "q-sync.ps1" }) do
        local data = util.readFromFile(plugin_dir .. "/transport/" .. name, "rb")
        if data then writeIfChanged(bin .. "/" .. name, data) end
    end
end

--- Appends a new delta revision to Q/.q/ledger.tsv and generates/appends
-- immutable catch-up scripts under Q/.q/updates/ so other devices can check
-- whether they are up to date and download all changes asynchronously.
function Q:appendUpdateScripts(diff, fingerprint)
    local added_n = #(diff.added or {})
    local updated_n = #(diff.updated or {})
    if added_n == 0 and updated_n == 0 then return nil end

    local ledger_path = self.root .. "/" .. QTree.LEDGER_REL
    local updates_dir = self.root .. "/" .. QTree.UPDATES_REL
    if not util.makePath(updates_dir) then return nil end

    local existing_ledger = util.readFromFile(ledger_path, "rb")
    local ledger = QTree.parseLedger(existing_ledger)
    local next_seq = ledger.latest_seq + 1
    local ts = os.date("!%Y-%m-%dT%H:%M:%SZ")
    local inst = self:instanceId()

    -- 1. Append to Q/.q/ledger.tsv (create with header if new)
    local delta_tsv = QTree.formatLedgerDelta(next_seq, ts, inst, fingerprint, diff, not existing_ledger or existing_ledger == "")
    appendFile(ledger_path, delta_tsv)

    -- 2. Write immutable per-revision delta scripts (.sh and .ps1)
    local step_base = QTree.stepBaseName(next_seq, fingerprint)
    local step_sh = updates_dir .. "/" .. step_base .. ".sh"
    local step_ps1 = updates_dir .. "/" .. step_base .. ".ps1"
    util.writeToFile(QTree.renderUpdateStepSh(next_seq, ts, inst, fingerprint, diff), step_sh, true)
    util.writeToFile(QTree.renderUpdateStepPs1(next_seq, ts, inst, fingerprint, diff), step_ps1, true)

    -- 3. Auto-append one invocation line to master append-only catch-up scripts
    local master_sh = updates_dir .. "/q-update.sh"
    if not util.readFromFile(master_sh, "rb") then
        util.writeToFile(QTree.masterUpdateHeaderSh(), master_sh, true)
    end
    appendFile(master_sh, QTree.masterUpdateAppendLineSh(next_seq, step_base, added_n, updated_n, ts, inst))

    local master_ps1 = updates_dir .. "/q-update.ps1"
    if not util.readFromFile(master_ps1, "rb") then
        util.writeToFile(QTree.masterUpdateHeaderPs1(), master_ps1, true)
    end
    appendFile(master_ps1, QTree.masterUpdateAppendLinePs1(next_seq, step_base, added_n, updated_n, ts, inst))

    -- This device already holds the files it just published; advance local cursor
    if next_seq > self:readLocalCursor() then
        self:saveLocalCursor(next_seq)
    end
    return {
        seq = next_seq,
        added = added_n,
        updated = updated_n,
        step_base = step_base,
    }
end

--- Scans Q and publishes manifest, presence, and append-only ledger/update scripts.
-- Returns manifest, stats, delta_info or nil, error.
function Q:publish()
    local ok, err = util.makePath(self:sessionDir())
    if not ok then
        logger.warn("Q: cannot create", self:sessionDir(), err)
        return nil, err
    end
    self:seedTransport()
    local dir = self:sessionDir()
    local prev_manifest = QTree.parse(util.readFromFile(dir .. "/manifest.tsv", "rb") or "")
    local cache_settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/q_hashcache.lua")
    local cache = cache_settings:readSetting("files", {})
    local t0 = os.time()
    local manifest, stats = QTree.scan(fs, self.root, cache)
    cache_settings:saveSetting("files", cache)
    cache_settings:flush()
    local fp = QTree.fingerprint(manifest, md5string)
    writeIfChanged(dir .. "/manifest.tsv", QTree.serialize(manifest))
    local version = require("version"):getCurrentRevision()
    writeIfChanged(dir .. "/presence.json", QTree.presence{
        instanceId = self:instanceId(),
        device = Device.model or "unknown",
        app = DataStorage:getDataDir(),
        version = version or "unknown",
        fingerprint = fp,
        files = stats.files,
        bytes = stats.bytes,
        -- day resolution: presence does not churn the transport every 15 minutes
        lastSeenDay = os.date("!%Y-%m-%d"),
    })

    -- If ledger does not exist yet and Q already has files, seed revision 1 from full manifest;
    -- otherwise append only newly added or changed files.
    local ledger_exists = util.readFromFile(self.root .. "/" .. QTree.LEDGER_REL, "rb") ~= nil
    local diff = QTree.diff(ledger_exists and prev_manifest or {}, manifest)
    local delta = self:appendUpdateScripts(diff, fp)

    logger.info("Q: published", stats.files, "files,", stats.hashed, "hashed in", os.time() - t0, "s",
        delta and ("(rev " .. delta.seq .. " +" .. delta.added .. " ~" .. delta.updated .. ")") or "")
    return manifest, stats, delta
end

--- Triggers asynchronous background upload to Google Drive Q + local download of remote updates.
function Q:dispatchAsyncTransport()
    local script = self.root .. "/" .. QTree.META_DIR .. "/bin/q-sync.sh"
    local q_esc = self.root:gsub("'", "'\\''")
    local s_esc = script:gsub("'", "'\\''")
    if Device:isAndroid() then
        -- Best-effort non-blocking trigger via Termux RUN_COMMAND service (works when Termux
        -- has allow-external-apps=true); falls back cleanly without blocking UI.
        local cmd = string.format(
            "am startservice --user 0 -n com.termux/.app.RunCommandService -a com.termux.RUN_COMMAND "
            .. "--es com.termux.RUN_COMMAND_PATH '/data/data/com.termux/files/usr/bin/bash' "
            .. "--esa com.termux.RUN_COMMAND_ARGUMENTS '%s,sync-async' "
            .. "--ez com.termux.RUN_COMMAND_BACKGROUND true >/dev/null 2>&1 &",
            s_esc
        )
        local ok = pcall(os.execute, cmd)
        return ok and "termux" or nil
    else
        local cmd = string.format("Q='%s' bash '%s' sync-async >/dev/null 2>&1 &", q_esc, s_esc)
        local ok = pcall(os.execute, cmd)
        return ok and "shell" or nil
    end
end

--- User pressed "Sync now": hash new files, append update script, upload to Drive & pull async.
function Q:syncNow()
    local manifest, stats, delta = self:publish()
    if not manifest then
        UIManager:show(InfoMessage:new{ text = _("Q is not writable: ") .. tostring(stats) })
        return
    end
    local via = self:dispatchAsyncTransport()
    local lines = {}
    lines[#lines + 1] = string.format(_("Q scanned: %d files (%.1f MB)"), stats.files, stats.bytes / 1048576)
    if delta then
        lines[#lines + 1] = string.format(
            _("Appended update rev %04d (+%d added, ~%d updated)\nScript: Q/.q/updates/%s.sh"),
            delta.seq, delta.added, delta.updated, delta.step_base)
    else
        lines[#lines + 1] = _("No new local file changes to append.")
    end
    if via then
        lines[#lines + 1] = _("Async Google Drive upload & local download triggered in background.")
    else
        lines[#lines + 1] = _("Run in Termux: bash " .. self.root .. "/.q/bin/q-sync.sh sync-async")
    end
    UIManager:show(InfoMessage:new{ text = table.concat(lines, "\n"), timeout = 5 })
end

--- Compares this device's local Q files & cursor against Q/.q/ledger.tsv to check if up to date.
function Q:checkUpdates()
    local manifest, stats = self:publish()
    if not manifest then
        UIManager:show(InfoMessage:new{ text = _("Q is not writable: ") .. tostring(stats) })
        return
    end
    local ledger_text = util.readFromFile(self.root .. "/" .. QTree.LEDGER_REL, "rb") or ""
    local ledger = QTree.parseLedger(ledger_text)
    local plan = QTree.planCatchUp(ledger, manifest, self:readLocalCursor())
    local out = {
        "Q: " .. self.root,
        string.format("local cursor: seq %d   repository ledger: seq %d", plan.last_seq, plan.latest_seq),
        plan.up_to_date and "STATUS: UP TO DATE" or string.format("STATUS: BEHIND (%d file(s) missing/outdated)", #plan.to_download),
        "",
        "Async catch-up on any device:",
        "  Termux/Linux: bash " .. self.root .. "/.q/updates/q-update.sh",
        "  Check only:   bash " .. self.root .. "/.q/updates/q-update.sh check",
        "  Windows:      .\\Q\\.q\\updates\\q-update.ps1",
    }
    if #plan.to_download > 0 then
        out[#out + 1] = ""
        out[#out + 1] = "Files to download:"
        for i, item in ipairs(plan.to_download) do
            if i > 40 then
                out[#out + 1] = string.format("  … %d more", #plan.to_download - 40)
                break
            end
            out[#out + 1] = string.format("  [%s rev %04d] %s", item.reason, item.seq, item.path)
        end
    end
    UIManager:show(TextViewer:new{ title = _("Q update status"), text = table.concat(out, "\n"), text_type = "code" })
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
    local text = ("Q: %s\ntotal node count (entangled devices): %d / %d seen\nthis instance: %s (%d files, %.1f MB)\n\n"):format(
        self.root, state.node_count or 0, state.total_devices or 0, self:instanceId(), stats.files, stats.bytes / 1048576)
        .. QTree.report(state)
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
            { text = _("Sync now (Google Drive)"), callback = function() self:syncNow() end },
            { text = _("Check update status"), callback = function() self:checkUpdates() end },
            { text = _("Open Q"), callback = function() self:openInFileBrowser() end },
            { text = _("Entanglement status"), callback = function() self:showStatus() end },
            {
                text = _("Share & download ASAP (auto-sync)"),
                help_text = _("Uploads new local Q files and downloads remote updates asynchronously as soon as KOReader opens, resumes, or detects changes."),
                checked_func = function() return self:syncAsap() end,
                callback = function()
                    G_reader_settings:saveSetting("q_sync_asap", not self:syncAsap())
                    if self:syncAsap() then self:schedule(1) end
                end,
            },
            {
                text = _("Watch Q every 30 seconds"),
                help_text = _("While KOReader is on screen, Q watches for new files every 30 s (mtime-cached) and updates Q/.q/ledger.tsv + catch-up scripts."),
                checked_func = function() return self:publishing() end,
                callback = function()
                    G_reader_settings:saveSetting("q_publish", not self:publishing())
                    self:onKosQPublishChanged()
                end,
            },
            { text = _("Publish & generate update script"), callback = function()
                local _m, stats, delta = self:publish()
                local msg
                if not stats then
                    msg = _("Publish failed.")
                elseif delta then
                    msg = ("%d files published. Appended rev %04d (+%d ~%d)."):format(stats.files, delta.seq, delta.added, delta.updated)
                else
                    msg = ("%d files published (no new changes)."):format(stats.files)
                end
                UIManager:show(InfoMessage:new{ text = msg, timeout = 3 })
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
