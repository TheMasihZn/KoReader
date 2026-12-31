-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
IntelliJ builds: what the IDE builds shows up in KOReader's menu.

Tools > IntelliJ builds (and a tile on the UniOS home screen) lists, newest first:
  * Android apps (.apk)        -> Install (Android's installer), or open the folder
  * KOReader plugins           -> Install into KOReader (a .koplugin folder or zip), active after restart
  * Lua scripts (.lua)         -> Run inside KOReader (asks first), or view
  * Jars (.jar)                -> Open in the IDE (APKintellij), or view the folder
  * Reports (txt, md, html, …) -> Open in KOReader          (only from the Q builds folder)

Where it looks (Settings in the same menu adds more):
  <Q>/builds                 build outputs synced from every device (PC Gradle, APKintellij)
  <storage>/APKintellij      the IntelliJ-on-Android app's shared folder
  <storage>/Download         downloads (apps, jars and plugins only)
]]

local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local T = ffiUtil.template

local Outputs = require("outputs")

local IDE_PACKAGE = "dev.apkintellij" -- IntellijCommunityAndroidCentral (APKintellij)

local KIND_TITLE = {
    apk = _("Android apps"), koplugin = _("KOReader plugins"), jar = _("Jars"),
    lua = _("Lua scripts"), zip = _("Archives"), report = _("Reports"),
}

local function storage()
    if Device:isAndroid() then
        local ok, android = pcall(require, "android")
        if ok and android.getExternalStoragePath then return android.getExternalStoragePath() end
    end
    return os.getenv("HOME") or "."
end

local function qRoot()
    return require("apps/kos/qfractal").here()
end

local function shellQuote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

local function humanSize(n)
    if n >= 1024 * 1024 then return ("%.1f MB"):format(n / 1048576) end
    if n >= 1024 then return ("%d KB"):format(math.floor(n / 1024)) end
    return n .. " B"
end

local IdeOutputs = WidgetContainer:extend{
    name = "ideoutputs",
    is_doc_only = false,
}

function IdeOutputs:init()
    self.ui.menu:registerToMainMenu(self)
end

function IdeOutputs:roots()
    local roots = { qRoot() .. "/builds", storage() .. "/APKintellij", storage() .. "/Download" }
    for _, extra in ipairs((G_reader_settings:readSetting("ideoutputs_folders") or {})) do roots[#roots + 1] = extra end
    return roots
end

--- Everything found, with reports and loose archives only from the Q builds folder.
function IdeOutputs:scan()
    local builds = qRoot() .. "/builds"
    local list = {}
    for _, item in ipairs(Outputs.scan(self:roots(), lfs)) do
        if (item.kind ~= "report" and item.kind ~= "zip" and item.kind ~= "lua") or item.root == builds then
            list[#list + 1] = item
        end
    end
    return list
end

function IdeOutputs:itemMenu(item)
    local when = os.date("%Y-%m-%d %H:%M", item.mtime)
    local entries = {}
    local function add(text, cb) entries[#entries + 1] = { text = text, callback = cb, keep_menu_open = true } end
    if item.kind == "apk" then
        add(_("Install (Android installer)"), function() self:installApk(item.path) end)
    elseif item.kind == "koplugin" then
        add(_("Install into KOReader"), function() self:installPlugin(item) end)
    elseif item.kind == "lua" then
        add(_("Run inside KOReader"), function() self:runLua(item.path) end)
        add(_("View"), function() self:openFile(item.path) end)
    elseif item.kind == "jar" then
        add(_("Run in a sandbox"), function() self:openJar("run", item.path) end)
        add(_("Look inside in IntelliJ"), function() self:openJar("ide", item.path) end)
    else
        add(_("Open"), function() self:openFile(item.path) end)
    end
    add(_("Show in file browser"), function() self:showFolder(item.path) end)
    add(T(_("Info: %1, %2"), humanSize(item.size), when), function()
        UIManager:show(InfoMessage:new{ text = item.path })
    end)
    return entries
end

function IdeOutputs:buildMenu()
    local list = self:scan()
    local menu = {}
    if #list == 0 then
        menu[1] = { text = T(_("Nothing built yet. Put build outputs in %1"), qRoot() .. "/builds"), enabled = false }
    end
    for _, group in ipairs(Outputs.byKind(list)) do
        local sub = {}
        for i, item in ipairs(group.items) do
            if i > 40 then break end
            sub[#sub + 1] = {
                text = item.name,
                sub_item_table_func = function() return self:itemMenu(item) end,
            }
        end
        menu[#menu + 1] = { text = T("%1 (%2)", KIND_TITLE[group.kind] or group.kind, #group.items), sub_item_table = sub }
    end
    menu[#menu].separator = true
    menu[#menu + 1] = {
        text = _("Folders searched"),
        keep_menu_open = true,
        callback = function() self:editFolders() end,
    }
    menu[#menu + 1] = {
        text = _("Open IntelliJ (APKintellij)"),
        enabled_func = function() return Device:isAndroid() end,
        callback = function() self:launchIde() end,
    }
    return menu
end

function IdeOutputs:addToMainMenu(menu_items)
    menu_items.ide_outputs = {
        text = _("IntelliJ builds"),
        sorting_hint = "tools",
        sub_item_table_func = function() return self:buildMenu() end,
    }
end

-- UniOS: home screen tile
function IdeOutputs:launchApp()
    local ButtonDialog = require("ui/widget/buttondialog")
    require("apps/kos/listwindow").list{
        title = _("IntelliJ builds"),
        subtitle = T(_("%1 outputs"), #self:scan()),
        items = function() return self:windowItems(ButtonDialog) end,
    }
end

function IdeOutputs:windowItems(ButtonDialog)
    local list = self:scan()
    local item_table = {}
    for _, item in ipairs(list) do
        item_table[#item_table + 1] = {
            text = item.name,
            mandatory = KIND_TITLE[item.kind] or item.kind,
            callback = function()
                local buttons, dialog = {}, nil
                for _, entry in ipairs(self:itemMenu(item)) do
                    buttons[#buttons + 1] = {{ text = entry.text, callback = function()
                        UIManager:close(dialog)
                        entry.callback()
                    end }}
                end
                dialog = ButtonDialog:new{ title = item.path, buttons = buttons }
                UIManager:show(dialog)
            end,
        }
    end
    if #item_table == 0 then
        item_table[1] = { text = T(_("Nothing built yet. Put build outputs in %1"), qRoot() .. "/builds"), dim = true }
    end
    return item_table
end

function IdeOutputs:onShowIdeOutputs()
    self:launchApp()
    return true
end

function IdeOutputs:onLaunchIntelliJ()
    self:launchIde()
    return true
end

function IdeOutputs:editFolders()
    local dialog
    dialog = InputDialog:new{
        title = _("Extra folders with build outputs (one per line)"),
        description = T(_("Always searched: %1"), table.concat(self:roots(), "\n", 1, 3)),
        input = table.concat((G_reader_settings:readSetting("ideoutputs_folders") or {}), "\n"),
        allow_newline = true,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                local folders = {}
                for line in dialog:getInputText():gmatch("[^\n]+") do
                    line = util.trim(line)
                    if line ~= "" then folders[#folders + 1] = line end
                end
                G_reader_settings:saveSetting("ideoutputs_folders", folders)
                UIManager:close(dialog)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

--- Asks Android to install an APK (the user confirms in Android's installer).
function IdeOutputs:installApk(path)
    if not Device:isAndroid() then
        UIManager:show(InfoMessage:new{ text = T(_("Install on a phone: %1"), path) })
        return
    end
    local cmd = "am start -a android.intent.action.VIEW -t application/vnd.android.package-archive"
        .. " -d " .. shellQuote("file://" .. path) .. " >/dev/null 2>&1"
    local rc = os.execute(cmd)
    if not (rc == 0 or rc == true) then
        logger.warn("ideoutputs: installer intent failed", rc, cmd)
        UIManager:show(InfoMessage:new{
            text = T(_("Android did not open its installer. Open this file from Android's Files app:\n%1"), path),
        })
    end
end

function IdeOutputs:installPlugin(item)
    local name = item.name:gsub("%.zip$", "")
    if not name:match("%.koplugin$") then name = name .. ".koplugin" end
    local target = DataStorage:getDataDir() .. "/plugins/" .. name
    UIManager:show(ConfirmBox:new{
        text = T(_("Install %1 into KOReader?\n\nIt goes to %2 and runs after KOReader restarts."), item.name, target),
        ok_text = _("Install"),
        ok_callback = function()
            local ok, err
            if item.kind == "koplugin" and lfs.attributes(item.path, "mode") == "directory" then
                util.makePath(target)
                ok = os.execute("cp -r " .. shellQuote(item.path) .. "/. " .. shellQuote(target))
                ok = ok == 0 or ok == true
            else
                local Archiver = require("ffi/archiver")
                local reader = Archiver.Reader:new()
                ok = reader:open(item.path)
                if ok then
                    util.makePath(target)
                    for entry in reader:iterate() do
                        local rel = entry.path:gsub("^[^/]*%.koplugin/", "")
                        if entry.mode == "file" and not rel:find("%.%.") then
                            local dest = target .. "/" .. rel
                            util.makePath(dest:match("^(.*)/[^/]*$"))
                            ok = reader:extractToPath(entry.path, dest) and ok
                        end
                    end
                    reader:close()
                else
                    err = _("Cannot read the archive.")
                end
            end
            UIManager:show(InfoMessage:new{
                text = ok and T(_("Installed. Restart KOReader to load %1."), name) or (err or _("Install failed.")),
            })
        end,
    })
end

function IdeOutputs:runLua(path)
    UIManager:show(ConfirmBox:new{
        text = T(_("Run %1 inside KOReader?\n\nA script can do anything KOReader can. Run only your own."), path),
        ok_text = _("Run"),
        ok_callback = function()
            local ok, result = pcall(dofile, path)
            UIManager:show(InfoMessage:new{
                text = ok and T(_("Done. Result: %1"), tostring(result)) or T(_("Error: %1"), tostring(result)),
            })
        end,
    })
end

function IdeOutputs:openFile(path)
    local ReaderUI = require("apps/reader/readerui")
    ReaderUI:showReader(path)
end

function IdeOutputs:showFolder(path)
    local dir = path:match("^(.*)/[^/]*$")
    local FileManager = require("apps/filemanager/filemanager")
    if FileManager.instance then
        FileManager.instance.file_chooser:changeToPath(dir, path)
    else
        FileManager:showFiles(dir, path)
    end
end

function IdeOutputs:openJar(how, path)
    local choice = require("apps/kos/openfile").choice(how, path)
    if choice then choice.open() else self:openInIde(path) end
end

function IdeOutputs:openInIde(path)
    local ok, IdeHandoff = pcall(require, "apps/kos/idehandoff")
    local package = G_reader_settings:readSetting("kos_ide_package") or IDE_PACKAGE
    if ok then
        local cmd = IdeHandoff.command(path, package):gsub("%-t '[^']*'", "-t '*/*'")
        local rc = os.execute(cmd .. " >/dev/null 2>&1")
        if rc == 0 or rc == true then return end
    end
    self:launchIde()
end

--- Package name of this KOReader (on Android the process name, e.g. org.koreader.launcher.fdroid).
local function ownPackage()
    local f = io.open("/proc/self/cmdline", "rb")
    if not f then return end
    local name = (f:read("*a") or ""):match("^[%w%._]+")
    f:close()
    return name
end

--- The IntelliJ packed into this APK (one package): dev.apkintellij.MainActivity, process ":ide".
function IdeOutputs:launchBundledIde()
    local own = ownPackage()
    if not own or not own:find("%.") then return false end
    local p = io.popen("am start -n " .. shellQuote(own .. "/dev.apkintellij.MainActivity") .. " 2>&1")
    if not p then return false end
    local out = p:read("*a") or ""
    p:close()
    logger.info("IdeOutputs: bundled IntelliJ:", out)
    return not out:find("Error") and not out:find("does not exist")
end

function IdeOutputs:launchIde()
    if require("apps/kos/nativewindow").available() then -- in a window of UniOS, like every app
        local AppRegistry = require("apps/kos/appregistry")
        AppRegistry:launch(AppRegistry.app("intellij"))
        return
    end
    if self:launchBundledIde() then return end
    local package = G_reader_settings:readSetting("kos_ide_package") or IDE_PACKAGE
    local rc = os.execute("monkey -p " .. shellQuote(package) .. " -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1")
    if not (rc == 0 or rc == true) then
        rc = os.execute("am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "
            .. shellQuote(package) .. " >/dev/null 2>&1")
    end
    if not (rc == 0 or rc == true) then
        UIManager:show(InfoMessage:new{
            text = T(_("IntelliJ (%1) is not installed. Get APKintellij from\nhttps://github.com/TheMasihZn/IntellijCommunityAndroidCentral/releases"), package),
        })
    end
end

return IdeOutputs
