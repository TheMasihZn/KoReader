-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Updates: replacement files for KOReader's own apps (not add-ons).

* "Install update…": pick a .zip. Also: tap such a zip in Files.
  A zip is an update if it has files like `frontend/apps/kos/appwindow.lua`
  (the same folders as the fork's source). They are put in koreader/overrides/files/.
* "Edit a built-in file": makes an editable copy of a built-in app file
  (e.g. apps/kos/appwindow); edit it in the Text editor or Studio.
* Tap an entry to switch it on or off. Hold for more (edit, previous version, delete).
* Changes apply after a restart. Built-in files are never modified.

The mechanism is apps/kos/overrides.lua.
]]

local BD = require("ui/bidi")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")
local OnlineUpdate = require("apps/kos/onlineupdate")
local Overrides = require("apps/kos/overrides")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local Updates = WidgetContainer:extend{
    name = "updates",
}

function Updates:init()
    -- Up and running for a while: the replacement files work, clear the safety counter.
    UIManager:scheduleIn(5, function() Overrides.markStarted() end)
    -- Closing KOReader yourself is never a failed start.
    if not UIManager._kos_quit_hooked then
        UIManager._kos_quit_hooked = true
        local orig_quit = UIManager.quit
        UIManager.quit = function(...)
            pcall(Overrides.markStarted)
            return orig_quit(...)
        end
    end
    -- A zip with replacement files, tapped in Files, is offered by the App installer (it calls offerZip).
    self.ui.menu:registerToMainMenu(self)
    -- .kos = one-file OS package (package.json + files/…): tapping it in Files offers to install it.
    require("apps/kos/filehandlers"):register{
        id = "kos_package",
        title = _("Install package"),
        extensions = { "kos" },
        open = function(file) Updates.offerPackage(file) end,
    }
    -- Compiled files: look inside for what can run and send it to Android / the system underneath.
    require("apps/kos/filehandlers"):register{
        id = "kos_runner",
        title = _("Run what is inside"),
        extensions = { "kos", "record" },
        open = function(file)
            if not require("apps/kos/runner").show(file) then
                UIManager:show(InfoMessage:new{ text = _("Nothing in this file can run.") })
            end
        end,
    }
    -- Online: look for a newer kos package a while after start (at most every 12 h, only when online).
    UIManager:scheduleIn(20, function() self:checkOnline(true) end)
end

function Updates:addToMainMenu(menu_items)
    menu_items.kos_updates = {
        text = _("Updates"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

local function restartNote()
    UIManager:askForRestart(_("Restart KOReader for the change to take effect."))
end

--- Asks, then installs an update zip. Returns false if the zip isn't an update.
function Updates.offerZip(zip_file, open_normally)
    local info = Overrides.inspectZip(zip_file)
    if not info then return false end
    local lines = {}
    for i, m in ipairs(info.modules) do
        if i > 12 then
            table.insert(lines, T(_("… and %1 more"), #info.modules - 12))
            break
        end
        table.insert(lines, "• " .. m.module)
    end
    UIManager:show(ConfirmBox:new{
        text = T(_("Update “%1” replaces these built-in files:\n%2\n\nThe built-in files stay as they are. You can switch each one off later.\n\nInstall?"),
            info.name, table.concat(lines, "\n")),
        ok_text = _("Install"),
        ok_callback = function()
            local n, err = Overrides.installZip(zip_file, info)
            if n then
                UIManager:askForRestart(T(_("%1 files installed.\n\nRestart KOReader to use them."), n))
            else
                UIManager:show(InfoMessage:new{ text = T(_("Install failed: %1"), tostring(err)), icon = "notice-warning" })
            end
        end,
        other_buttons = open_normally and {{
            { text = _("Open as file"), callback = open_normally },
        }} or nil,
        other_buttons_first = true,
    })
    return true
end

function Updates:editFile(path)
    local PluginLoader = require("pluginloader")
    local editor = PluginLoader:getPluginInstance("texteditor")
    if editor and editor.checkEditFile then
        editor:checkEditFile(path)
    else
        UIManager:show(InfoMessage:new{ text = T(_("Open this file in a text editor:\n%1"), BD.filepath(path)) })
    end
end

function Updates:itemMenu(item, reopen)
    local dialog
    local function act(fn) return function() UIManager:close(dialog); fn() end end
    dialog = ButtonDialog:new{
        title = item.module,
        buttons = {
            {
                { text = item.enabled and _("Switch off") or _("Switch on"), callback = act(function()
                    Overrides.setEnabled(item.module, not item.enabled)
                    restartNote()
                    reopen()
                end) },
                { text = _("Edit"), callback = act(function() self:editFile(item.path) end) },
            },
            {
                { text = _("Previous version"), enabled = Overrides.hasOld(item.module), callback = act(function()
                    if Overrides.restoreOld(item.module) then restartNote() end
                    reopen()
                end) },
                { text = _("Delete"), callback = act(function()
                    UIManager:show(ConfirmBox:new{
                        text = T(_("Delete the replacement for %1?\nThe built-in file is used again after a restart."), item.module),
                        ok_text = _("Delete"),
                        ok_callback = function()
                            Overrides.remove(item.module)
                            restartNote()
                            reopen()
                        end,
                    })
                end) },
            },
        },
    }
    UIManager:show(dialog)
end

function Updates:chooseBuiltin(reopen)
    local modules = Overrides.builtinModules()
    local have = {}
    for _, it in ipairs(Overrides.list()) do have[it.module] = true end
    local items = {}
    for _, m in ipairs(modules) do
        table.insert(items, {
            text = m,
            mandatory = have[m] and _("already edited") or nil,
            module = m,
        })
    end
    local menu
    menu = Menu:new{
        title = _("Edit a built-in file"),
        subtitle = _("Makes your own copy. The built-in one stays."),
        item_table = items,
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
        onMenuSelect = function(_, item)
            UIManager:close(menu)
            local path, err = Overrides.copyBuiltin(item.module)
            if not path then
                UIManager:show(InfoMessage:new{ text = T(_("Could not make a copy: %1"), tostring(err)), icon = "notice-warning" })
                return
            end
            reopen()
            self:editFile(path)
        end,
        close_callback = function() UIManager:close(menu) end,
    }
    UIManager:show(menu)
end

function Updates:chooseZip()
    local PathChooser = require("ui/widget/pathchooser")
    local start = require("datastorage"):getDataDir()
    UIManager:show(PathChooser:new{
        select_directory = false,
        file_filter = function(f) return f:lower():match("%.zip$") ~= nil end,
        path = start,
        onConfirm = function(file)
            -- a one-file package (package.json + files/…): copies every file to its place
            if not Updates.offerPackage(file, true) and not Updates.offerZip(file) then
                UIManager:show(InfoMessage:new{
                    text = _("This zip has no replacement files.\n\nExpected files like frontend/apps/kos/appwindow.lua inside it. For add-ons (plugins), tap the zip in Files instead."),
                })
            end
        end,
    })
end

--- Asks, then installs a one-file package (.kos, or a .zip with package.json + files/).
-- Returns false if the file isn't a package.
function Updates.offerPackage(file, quiet)
    local pkg = OnlineUpdate.inspect(file)
    if not pkg then
        if quiet then return false end
        UIManager:show(InfoMessage:new{ text = _("This is not a kos package: it has no files/ folder inside.") })
        return false
    end
    UIManager:show(ConfirmBox:new{
        text = T(_("Package “%1” (%2) puts %3 files in place. The files it replaces are kept, so it can be undone.\n\nInstall?"), pkg.name, pkg.id, #pkg.files),
        ok_text = _("Install"),
        ok_callback = function()
            local n, skipped = OnlineUpdate.install(file, pkg)
            if n then restartNote() else
                UIManager:show(InfoMessage:new{ text = T(_("Install failed: %1"), tostring(skipped)), icon = "notice-warning" })
            end
        end,
    })
    return true
end

--- Looks for a newer kos package online and offers it. quiet: automatic check (no messages unless
-- there is an update, at most every 12 h, never brings Wi-Fi up).
function Updates:checkOnline(quiet)
    local NetworkMgr = require("ui/network/manager")
    local now = os.time()
    if quiet then
        if not NetworkMgr:isOnline() then return end
        local last = G_reader_settings:readSetting("kos_update_checked") or 0
        if now - last < 12 * 3600 then return end
    end
    local function run()
        G_reader_settings:saveSetting("kos_update_checked", now)
        local pkg, err = OnlineUpdate.latest()
        if not pkg then
            if not quiet then UIManager:show(InfoMessage:new{ text = T(_("Could not check for updates: %1"), tostring(err)) }) end
            return
        end
        if not OnlineUpdate.isNew(pkg) then
            if not quiet then UIManager:show(InfoMessage:new{ text = T(_("Up to date (%1)."), pkg.id) }) end
            return
        end
        UIManager:show(ConfirmBox:new{
            text = T(_("A new version is online: %1\n\n%2\n\nDownload and install it? The files it replaces are kept, so it can be undone."), pkg.id, pkg.notes),
            ok_text = _("Install"),
            ok_callback = function()
                UIManager:show(InfoMessage:new{ text = _("Downloading…"), timeout = 1 })
                UIManager:nextTick(function()
                    local zip, derr = OnlineUpdate.download(pkg)
                    if not zip then
                        UIManager:show(InfoMessage:new{ text = T(_("Download failed: %1"), tostring(derr)), icon = "notice-warning" })
                        return
                    end
                    local n, skipped = OnlineUpdate.install(zip)
                    if not n then
                        UIManager:show(InfoMessage:new{ text = T(_("Install failed: %1"), tostring(skipped)), icon = "notice-warning" })
                        return
                    end
                    if #skipped > 0 then
                        UIManager:show(InfoMessage:new{ text = T(_("%1 files installed, %2 skipped (broken):\n%3"), n, #skipped, table.concat(skipped, "\n")) })
                    end
                    restartNote()
                end)
            end,
        })
    end
    if quiet then run() else NetworkMgr:runWhenOnline(run) end
end

function Updates:launchApp()
    if self.window then
        self.window.reload()
        require("apps/kos/windows").raise(self.window.moved_to or self.window)
        return
    end
    self.window = require("apps/kos/listwindow").list{
        title = _("Updates"),
        subtitle = T(_("Replacement files for built-in apps · %1"), #Overrides.list()),
        items = function() return self:items() end,
        on_close = function() self.window = nil end,
    }
end

function Updates:items()
    local reopen = function() UIManager:nextTick(function() self:launchApp() end) end
    local list = Overrides.list()
    local items = {}
    if Overrides.safe_off then
        table.insert(items, {
            text = _("⚠ Switched off: KOReader didn't start three times"),
            callback = function()
                UIManager:show(InfoMessage:new{
                    text = _("KOReader didn't finish starting three times in a row while replacement files were on, so all of them were switched off.\n\nSwitch them on one at a time (tap) to find the one that breaks."),
                })
            end,
        })
    end
    table.insert(items, { text = _("Check online for updates"), callback = function() self:checkOnline(false) end })
    if OnlineUpdate.installed().backup then
        table.insert(items, { text = T(_("Undo online update (%1)"), OnlineUpdate.installed().id or "?"), callback = function()
            UIManager:show(ConfirmBox:new{
                text = _("Put back the files the last online update replaced?"),
                ok_text = _("Undo"),
                ok_callback = function()
                    local n, err = OnlineUpdate.rollback()
                    if n then restartNote() else UIManager:show(InfoMessage:new{ text = T(_("Undo failed: %1"), tostring(err)) }) end
                end,
            })
        end })
    end
    table.insert(items, { text = _("Install update from a .zip…"), callback = function() self:chooseZip() end })
    table.insert(items, { text = _("Edit a built-in file…"), callback = function() self:chooseBuiltin(reopen) end, separator = true })
    if #list == 0 then
        table.insert(items, { text = _("No replacement files yet."), dim = true })
    end
    for _, item in ipairs(list) do
        local state = item.enabled and (item.active and _("on") or _("on after restart")) or _("off")
        if item.enabled == false and item.active then state = _("off after restart") end
        table.insert(items, {
            text = item.module,
            mandatory = (item.bundle and (item.bundle .. " · ") or "") .. state,
            callback = function()
                Overrides.setEnabled(item.module, not item.enabled)
                restartNote()
                reopen()
            end,
            hold_callback = function() self:itemMenu(item, reopen) end,
        })
    end
    return items
end

return Updates
