-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
App installer for UniOS.

* Tap a .zip in the file browser: if it contains a KOReader plugin/app
  (a `something.koplugin/` folder with a `main.lua`, at any depth, or
  `main.lua` + `_meta.lua` at the top of the zip), you're offered to install it
  into koreader/plugins/. Any other zip opens as before.
* Long-press a .zip: "Install app" is in the file menu too.
* Open "App installer" from the home screen to see installed apps and remove them.
* "Paste an app": paste a whole reply from Claude; every file marked
  `unios-file: <app>/<file>` is installed (apps/kos/pasteinstall.lua).
  Web apps go to Q/microapps/ (shared to every device) and open at once.

Installing never runs code from the zip: it only extracts files. The new app
runs after KOReader restarts. The other devices of the user get it too (apps/kos/everywhere.lua).
]]

local Archiver = require("ffi/archiver")
local BD = require("ui/bidi")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiUtil = require("ffi/util")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local T = ffiUtil.template

local AppInstaller = WidgetContainer:extend{
    name = "appinstaller",
}

local Everywhere = require("apps/kos/everywhere")
Everywhere.installer = AppInstaller

local function pluginsDir()
    return DataStorage:getDataDir() .. "/plugins"
end

local function isZip(file)
    return type(file) == "string" and file:lower():match("%.zip$") ~= nil
end

-- A plugin folder name may only contain safe characters.
local function cleanName(name)
    name = name:gsub("%.koplugin$", ""):gsub("[^%w_%-%.]", "")
    if name == "" or name:sub(1, 1) == "." then return nil end
    return name
end

--- Looks inside a zip for plugins, without extracting or running anything.
-- @treturn table|nil list of { name = "foo", prefix = "path/in/zip/foo.koplugin/", files = n }
function AppInstaller.inspect(zip_file)
    local arc = Archiver.Reader:new()
    if not arc:open(zip_file) then
        return nil
    end
    local roots, order = {}, {}
    local has_top_main, has_top_meta, top_files = false, false, 0
    for entry in arc:iterate() do
        local path = entry.path
        if entry.mode == "file" then
            -- "anything/foo.koplugin/…" (also catches GitHub's "Repo-main/foo.koplugin/…")
            local prefix, folder = path:match("^(.-([^/]+%.koplugin)/)")
            if prefix then
                local root = roots[prefix]
                if not root then
                    root = { name = cleanName(folder), prefix = prefix, files = 0, has_main = false }
                    roots[prefix] = root
                    table.insert(order, root)
                end
                root.files = root.files + 1
                if path == prefix .. "main.lua" then
                    root.has_main = true
                end
            else
                top_files = top_files + 1
                if path == "main.lua" then has_top_main = true end
                if path == "_meta.lua" then has_top_meta = true end
            end
        end
    end
    arc:close()

    local found = {}
    for _, root in ipairs(order) do
        if root.has_main and root.name then
            table.insert(found, root)
        end
    end
    -- A zip of a plugin's contents, without the .koplugin folder: name it after the zip.
    if #found == 0 and has_top_main and has_top_meta then
        local _, filename = util.splitFilePathName(zip_file)
        local name = cleanName(filename:gsub("%.[Zz][Ii][Pp]$", ""):gsub("%-main$", ""):gsub("%-master$", ""))
        if name then
            table.insert(found, { name = name, prefix = "", files = top_files, has_main = true })
        end
    end
    return #found > 0 and found or nil
end

local function extractPlugin(zip_file, plugin, dest_dir)
    local arc = Archiver.Reader:new()
    if not arc:open(zip_file) then
        return false, _("Could not open the zip file.")
    end
    local ok_all, count = true, 0
    for entry in arc:iterate() do
        local path = entry.path
        if entry.mode == "file" and path:sub(1, #plugin.prefix) == plugin.prefix then
            local rel = path:sub(#plugin.prefix + 1)
            -- Refuse anything that would escape the plugin folder.
            if rel ~= "" and not rel:find("..", 1, true) and rel:sub(1, 1) ~= "/" then
                if arc:extractToPath(path, dest_dir .. "/" .. rel) then
                    count = count + 1
                else
                    ok_all = false
                    logger.warn("AppInstaller: failed to extract", path, arc.err)
                end
            end
        end
    end
    arc:close()
    if not ok_all or count == 0 then
        return false, _("Some files could not be extracted.")
    end
    if lfs.attributes(dest_dir .. "/main.lua", "mode") ~= "file" then
        return false, _("The app has no main.lua.")
    end
    return true
end

--- Installs one plugin from a zip into koreader/plugins/<name>.koplugin.
-- An existing copy is only replaced once the new one extracted fine.
function AppInstaller.install(zip_file, plugin)
    local dir = pluginsDir()
    util.makePath(dir)
    local dest = dir .. "/" .. plugin.name .. ".koplugin"
    local staging = dest .. ".installing"
    local backup = dest .. ".old"
    if lfs.attributes(staging, "mode") then ffiUtil.purgeDir(staging) end
    if lfs.attributes(backup, "mode") then ffiUtil.purgeDir(backup) end

    local ok, err = extractPlugin(zip_file, plugin, staging)
    if not ok then
        if lfs.attributes(staging, "mode") then ffiUtil.purgeDir(staging) end
        return false, err
    end
    if lfs.attributes(dest, "mode") then
        local renamed, rerr = os.rename(dest, backup)
        if not renamed then
            ffiUtil.purgeDir(staging)
            return false, T(_("Could not replace the old version: %1"), tostring(rerr))
        end
    end
    local moved, merr = os.rename(staging, dest)
    if not moved then
        if lfs.attributes(backup, "mode") then os.rename(backup, dest) end
        ffiUtil.purgeDir(staging)
        return false, T(_("Could not install: %1"), tostring(merr))
    end
    if lfs.attributes(backup, "mode") then ffiUtil.purgeDir(backup) end
    return true
end

local function afterInstall(names)
    UIManager:askForRestart(T(_("Installed: %1\n\nRestart KOReader to start using it."), table.concat(names, ", ")))
end

--- Asks before installing what a zip contains. Returns false if it's not an app zip.
function AppInstaller.offer(zip_file, open_normally)
    local found = AppInstaller.inspect(zip_file)
    if not found then
        -- Not an add-on: maybe an update with replacement files for built-in apps.
        local updates = require("pluginloader"):getPluginInstance("updates")
        if updates and updates.offerZip then
            local ok, shown = pcall(updates.offerZip, zip_file, open_normally)
            return ok and shown or false
        end
        return false
    end
    local lines, names = {}, {}
    for _, p in ipairs(found) do
        local exists = lfs.attributes(pluginsDir() .. "/" .. p.name .. ".koplugin", "mode") ~= nil
        table.insert(lines, T(exists and _("• %1 (%2 files, replaces the installed one)") or _("• %1 (%2 files)"),
            p.name, p.files))
        table.insert(names, p.name)
    end
    local text = T(_("This zip contains:\n%1\n\nInstall into %2?\n\nApps can do anything KOReader can. Only install apps you trust."),
        table.concat(lines, "\n"), BD.dirpath(pluginsDir()))
    UIManager:show(ConfirmBox:new{
        text = text,
        ok_text = _("Install"),
        ok_callback = function()
            local installed, errors = {}, {}
            for _, p in ipairs(found) do
                local ok, err = AppInstaller.install(zip_file, p)
                if ok then
                    table.insert(installed, p.name)
                else
                    table.insert(errors, p.name .. ": " .. tostring(err))
                end
            end
            if #errors > 0 then
                UIManager:show(InfoMessage:new{
                    text = T(_("Install failed:\n%1"), table.concat(errors, "\n")),
                    icon = "notice-warning",
                })
            end
            if #installed > 0 then
                local kept, why = Everywhere.keep(zip_file, installed)
                if not kept then logger.warn("AppInstaller: not shared with the other devices:", why) end
                afterInstall(installed)
            end
        end,
        other_buttons = open_normally and {{
            { text = _("Open as file"), callback = open_normally },
        }} or nil,
        other_buttons_first = true,
    })
    return true
end

-- Tapping a zip anywhere (file browser, history, collections) goes through here.
if type(filemanagerutil.openFile) == "function" and not filemanagerutil._appinstaller_wrapped then
    filemanagerutil._appinstaller_wrapped = true
    local orig_openFile = filemanagerutil.openFile
    filemanagerutil.openFile = function(ui, file, ...)
        if isZip(file) and G_reader_settings:nilOrTrue("appinstaller_on_tap") then
            local args = { n = select("#", ...), ... }
            local ok, offered = pcall(AppInstaller.offer, file, function()
                orig_openFile(ui, file, unpack(args, 1, args.n))
            end)
            if ok and offered then
                return
            end
            if not ok then
                logger.warn("AppInstaller: could not inspect", file, offered)
            end
        end
        return orig_openFile(ui, file, ...)
    end
end

local function qRoot() return require("apps/kos/qfractal").here() end

--- Guides in <koreader>/doc/guides are copied into Q/docs at every start (only when changed),
-- so the documentation of each update is in Q, on every device, ready to be read.
local function guidesToQ()
    local DataStorage = require("datastorage")
    local src
    for _, dir in ipairs{ "./doc/guides", DataStorage:getDataDir() .. "/doc/guides",
                          DataStorage:getDataDir() .. "/overrides/files/doc/guides" } do
        if lfs.attributes(dir, "mode") == "directory" then src = dir; break end
    end
    if not src then return end
    local dst = qRoot() .. "/docs"
    util.makePath(dst)
    for name in lfs.dir(src) do
        if name:match("%.md$") then
            local a = io.open(src .. "/" .. name, "rb")
            local text = a and a:read("*a"); if a then a:close() end
            local b = io.open(dst .. "/" .. name, "rb")
            local old = b and b:read("*a"); if b then b:close() end
            if text and text ~= old then
                local w = io.open(dst .. "/" .. name, "wb")
                if w then w:write(text); w:close() end
            end
        end
    end
end

function AppInstaller:init()
    pcall(guidesToQ)
    pcall(function() require("apps/kos/toipa").installClipboardHook() end)
    if self.ui.addFileDialogButtons then
        self.ui:addFileDialogButtons("appinstaller", function(file, is_file)
            if is_file and isZip(file) then
                return {
                    {
                        text = _("Install app"),
                        callback = function()
                            local fc = self.ui.file_chooser
                            if fc and fc.file_dialog then
                                UIManager:close(fc.file_dialog)
                            end
                            if not AppInstaller.offer(file) then
                                UIManager:show(InfoMessage:new{
                                    text = _("No app found in this zip.\n\nAn app zip contains a folder ending in .koplugin with a main.lua inside."),
                                })
                            end
                        end,
                    },
                }
            end
        end)
    end
end

--- Opens a web micro-app from Q/microapps through the local micro-app server (Colab AI plugin).
function AppInstaller.openMicroApp(name)
    local Device = require("device")
    local colab = require("pluginloader"):getPluginInstance("colabai")
    local port = G_reader_settings:readSetting("colab_microapp_port") or 8790
    if colab and colab.startMicroAppServer then
        local ok, err = colab:startMicroAppServer()
        if not ok then
            UIManager:show(InfoMessage:new{ text = T(_("Could not start the micro-app server: %1"), tostring(err)) })
            return
        end
    end
    local url = string.format("http://127.0.0.1:%d/%s/", port, name)
    local ok, err = pcall(Device.openLink, Device, url)
    if not ok then
        UIManager:show(InfoMessage:new{ text = T(_("Open this in a browser:\n%1\n\n(%2)"), url, tostring(err)) })
    end
end

--- Installs every marked file in a pasted text (a reply from Claude). Used by
-- "Paste an app", by the clipboard command and by the Overview search bar.
function AppInstaller.installFromText(text)
    local PasteInstall = require("apps/kos/pasteinstall")
    local files, problems = PasteInstall.parse(text)
    local units = PasteInstall.group(files)
    if #units == 0 then
        UIManager:show(InfoMessage:new{ text = _("No marked files found.") ..
            (#problems > 0 and ("\n\n" .. table.concat(problems, "\n")) or "") })
        return
    end
    local dirs = { plugins = pluginsDir(), microapps = qRoot() .. "/microapps" }
    local done, failed, restart, web = {}, {}, false, nil
    for _, unit in ipairs(units) do
        local ok, err = PasteInstall.install(unit, dirs, lfs)
        if ok then
            table.insert(done, unit.name .. " (" .. #unit.files .. ")")
            if unit.kind == "plugin" then restart = true else web = web or unit.name end
        else
            table.insert(failed, unit.name .. ": " .. tostring(err))
        end
    end
    for _, p in ipairs(problems) do table.insert(failed, p) end
    local summary = T(_("Installed: %1"), #done > 0 and table.concat(done, ", ") or "-")
    if #failed > 0 then summary = summary .. "\n\n" .. T(_("Skipped:\n%1"), table.concat(failed, "\n")) end
    if restart then
        UIManager:askForRestart(summary .. "\n\n" .. _("Restart KOReader to start the new app."))
    elseif web then
        UIManager:show(ConfirmBox:new{
            text = summary, ok_text = _("Open"),
            ok_callback = function() AppInstaller.openMicroApp(web) end,
        })
    else
        UIManager:show(InfoMessage:new{ text = summary })
    end
end

--- Same, from the clipboard.
function AppInstaller.installFromClipboard()
    local Device = require("device")
    local ok, text = pcall(function() return Device.input.getClipboardText() end)
    if not ok or type(text) ~= "string" or text == "" then
        UIManager:show(InfoMessage:new{ text = _("The clipboard is empty. Copy a whole reply from Claude first.") })
        return
    end
    AppInstaller.installFromText(text)
end

--- Chat to app: a pasted chat becomes an app built to UniOS's standards by the OS's LLM.
function AppInstaller.appFromChat(chat_text)
    local InputDialog = require("ui/widget/inputdialog")
    local ChatToApp = require("apps/kos/chattoapp")
    if type(chat_text) ~= "string" or chat_text:match("^%s*$") then
        UIManager:show(InfoMessage:new{ text = _("Copy the chat first (the whole conversation), then try again.") })
        return
    end
    local dialog
    dialog = InputDialog:new{
        title = _("Make an app from this chat"),
        description = _("What do you want from the program in this chat? (Empty: rebuild it as it is.)"),
        input = "",
        allow_newline = true,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Make it"), is_enter_default = true, callback = function()
                local request = dialog:getInputText()
                UIManager:close(dialog)
                local messages = ChatToApp.buildMessages(chat_text, request, ChatToApp.osContext(qRoot(), lfs))
                local llm = require("pluginloader"):getPluginInstance("colabai")
                local working = InfoMessage:new{ text = _("The LLM is building the app…") }
                -- every action of the OS's LLM is written as a .action (apps/kos/actionfile)
                local Action = require("apps/kos/actionfile")
                local action = Action.new{ title = (request ~= "" and request or "rebuild the app in this chat"):sub(1, 80),
                    thread = "main", chat = "pasted chat (" .. #chat_text .. " characters)" }
                action:add{ ["do"] = "type", text = request, t = os.time() }
                local function saveAction()
                    local dir = qRoot() .. "/actions"
                    util.makePath(dir)
                    local f = io.open(dir .. "/" .. Action.fileName(os.time(), action.header.title), "wb")
                    if f then f:write(action:serialize()); f:close() end
                end
                local sent = llm and llm.complete and llm:complete(messages, function(reply)
                    UIManager:close(working)
                    action:add{ ["do"] = "output", value = reply, t = os.time() }
                    saveAction()
                    AppInstaller.installFromText(reply)
                end, function(err)
                    UIManager:close(working)
                    action:add{ ["do"] = "output", value = "error: " .. tostring(err), t = os.time() }
                    saveAction()
                    UIManager:show(InfoMessage:new{ text = T(_("The LLM could not build it: %1"), err) })
                end)
                if sent then
                    UIManager:show(working)
                else
                    -- No LLM set up here: hand the whole prompt to any chat (Claude, ChatGPT, Gemini).
                    local Device = require("device")
                    pcall(Device.input.setClipboardText, ChatToApp.asOnePrompt(messages))
                    UIManager:show(InfoMessage:new{ text = _("No LLM is set up on this device (Colab AI → Setup).\n\nThe full prompt is copied: paste it into Claude, ChatGPT or Gemini, copy the reply, and paste that into the search bar to install.") })
                end
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

--- "Paste an app": installs every marked file in a pasted reply.
function AppInstaller:pasteApp(on_done)
    local InputDialog = require("ui/widget/inputdialog")
    local PasteInstall = require("apps/kos/pasteinstall")
    local dialog
    dialog = InputDialog:new{
        title = _("Paste an app"),
        description = _("Paste a whole reply. Files marked \"unios-file: app/file\" are installed; everything else is ignored."),
        input = "",
        allow_newline = true,
        fullscreen = true,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Install"), is_enter_default = true, callback = function()
                local text = dialog:getInputText()
                UIManager:close(dialog)
                AppInstaller.installFromText(text)
                if on_done then on_done() end
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- The "App installer" app: installed apps, tap one to remove it.
local function installedApps(dir)
    local items = {}
    if lfs.attributes(dir, "mode") == "directory" then
        for entry in lfs.dir(dir) do
            if entry:match("%.koplugin$") and lfs.attributes(dir .. "/" .. entry, "mode") == "directory" then
                table.insert(items, entry:sub(1, -10))
            end
        end
    end
    table.sort(items)
    return items
end

function AppInstaller:launchApp()
    local dir = pluginsDir()
    require("apps/kos/listwindow").list{
        title = _("App installer"),
        subtitle = T(_("%1 installed in %2"), #installedApps(dir), BD.dirpath(dir)),
        items = function() return self:items() end,
    }
end

function AppInstaller:items()
    local dir = pluginsDir()
    local items = installedApps(dir)
    local PasteInstall = require("apps/kos/pasteinstall")
    local item_table = {
        {
            text = _("Paste an app (a reply from Claude)"),
            callback = function()
                self:pasteApp()
            end,
        },
        {
            text = _("Install from the clipboard (copied reply)"),
            callback = function()
                AppInstaller.installFromClipboard()
            end,
        },
        {
            text = _("Make an app from a chat (copied chat)"),
            callback = function()
                local Device = require("device")
                local ok, text = pcall(function() return Device.input.getClipboardText() end)
                AppInstaller.appFromChat(ok and text or nil)
            end,
        },
        {
            text = G_reader_settings:isTrue("kos_copy_as_ipa") and _("Copy as IPA: on") or _("Copy as IPA: off"),
            callback = function()
                G_reader_settings:flipNilOrFalse("kos_copy_as_ipa")
            end,
        },
        {
            text = _("How to install: tap a .zip in Explorer"),
            dim = true,
            callback = function()
                UIManager:show(InfoMessage:new{
                    text = T(_("Put an app's .zip anywhere on your device and tap it in Explorer.\n\nApps are installed into:\n%1"), BD.dirpath(dir)),
                })
            end,
        },
        {
            text = G_reader_settings:nilOrTrue("appinstaller_on_tap")
                and _("Tapping a zip offers to install: on") or _("Tapping a zip offers to install: off"),
            callback = function()
                G_reader_settings:flipNilOrTrue("appinstaller_on_tap")
            end,
        },
    }
    for i, item in ipairs(Everywhere.waiting()) do
        table.insert(item_table, i, {
            text = T(_("From your other devices: %1"), item.program),
            mandatory = _("Install"),
            callback = function()
                UIManager:show(ConfirmBox:new{
                    text = T(_("%1 was installed on another device of yours.\n\nInstall it here too? Apps can do anything KOReader can."), item.program),
                    ok_text = _("Install"),
                    ok_callback = function()
                        local ok, why = Everywhere.install(item)
                        if ok then return afterInstall({ item.program }) end
                        UIManager:show(InfoMessage:new{ text = T(_("Install failed:\n%1"), tostring(why)), icon = "notice-warning" })
                    end,
                    cancel_text = _("Not here"),
                    cancel_callback = function() Everywhere.refuse(item) end,
                })
            end,
        })
    end
    for _, name in ipairs(PasteInstall.microApps(qRoot() .. "/microapps", lfs)) do
        table.insert(item_table, {
            text = T(_("Web app: %1"), name),
            mandatory = _("Open"),
            callback = function() AppInstaller.openMicroApp(name) end,
        })
    end
    for _, name in ipairs(items) do
        table.insert(item_table, {
            text = name,
            mandatory = _("Remove"),
            callback = function()
                UIManager:show(ConfirmBox:new{
                    text = T(_("Remove %1?\n\nIts files in %2 will be deleted. Its settings are kept."), name, BD.dirpath(dir)),
                    ok_text = _("Remove"),
                    ok_callback = function()
                        local ok = ffiUtil.purgeDir(dir .. "/" .. name .. ".koplugin")
                        if ok then
                            UIManager:askForRestart(T(_("%1 was removed.\n\nRestart KOReader to finish."), name))
                        else
                            UIManager:show(InfoMessage:new{ text = T(_("Could not remove %1."), name), icon = "notice-warning" })
                        end
                    end,
                })
            end,
        })
    end
    return item_table
end

return AppInstaller
