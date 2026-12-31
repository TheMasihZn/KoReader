-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Overview: turns KOReader's file manager screen into a home screen.

Nothing in KOReader is removed or changed: Overview is a layer shown on top of the
file manager. "Explorer" in the search (or Back from a KOReader app) shows the
untouched file manager underneath; the next Home press brings Overview back.

@module koplugin.Overview
--]]

local ButtonDialog = require("ui/widget/buttondialog")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local util = require("util")
local _ = require("gettext")

local Bridge = require("overviewBridge")
local Store = require("overviewStore")

local Overview = WidgetContainer:extend{
    name = "overview",
    is_doc_only = false,
    screen = nil,
}

function Overview:init()
    self.layout = require("overviewHomeLayout")
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    if self:isHomeContext() and self:isEnabledAsHome() then
        UIManager:nextTick(function() self:show() end)
    end
end

--- Only over the file manager, never inside an open book.
function Overview:isHomeContext()
    return self.ui and not self.ui.document
end

function Overview:isEnabledAsHome()
    -- the Windows look has a desktop of its own; Overview then opens from the search button on the taskbar
    return G_reader_settings:nilOrTrue("overview_as_home") and not G_reader_settings:nilOrTrue("kos_win_look")
end

function Overview:onDispatcherRegisterActions()
    Dispatcher:registerAction("overview_show", {
        category = "none", event = "ShowOverview", title = _("Overview home screen"), general = true,
    })
end

function Overview:onShowOverview()
    self:show()
    return true
end

-- Android sends Resume when the activity comes back, e.g. after Home is pressed in another app
function Overview:onResume()
    if self:isHomeContext() and self:isEnabledAsHome() and not Overview.shared_screen then
        self:show()
    end
end

function Overview:show()
    -- one Overview on screen at a time, even if the file manager re-creates this plugin
    if Overview.shared_screen then return end
    -- the desktop would cover what Overview opens (files, KOReader apps)
    UIManager:broadcastEvent(require("ui/event"):new("KosCloseHome"))
    if not self.store and Bridge.isAndroid() then
        local db = Bridge.dbPath() -- nil when this APK's launcher has no Overview side
        if db then self.store = Store.open(db) end
    end
    Bridge.sync()
    self.apps = Bridge.apps()
    self.status = Bridge.status()
    local OverviewScreen = require("overviewScreen")
    self.screen = OverviewScreen:new{ plugin = self }
    Overview.shared_screen = self.screen
    UIManager:show(self.screen)
end

function Overview:hide()
    if self.screen then
        UIManager:close(self.screen)
    end
end

function Overview:onScreenClosed()
    self.screen = nil
    Overview.shared_screen = nil
end

function Overview:findKoreaderApp(action)
    for _i, app in ipairs(self.layout.koreaderApps) do
        if app.action == action then return app end
    end
end

function Overview:runKoreaderApp(app)
    self:hide()
    UIManager:nextTick(function()
        -- to all windows: with an app window open, the event of execute() ends there and never reaches the plugins
        Dispatcher:broadcast(app.action)
    end)
end

-- the query is also read as typed on another keyboard layout (apps/kos/layoutmap.lua)
local ok_lm, LayoutMap = pcall(require, "apps/kos/layoutmap")
if not ok_lm then LayoutMap = nil end

local function queryVariants(q)
    return LayoutMap and LayoutMap.variants(q) or { q:lower() }
end

--- needles: the list from queryVariants (as typed first)
local function contains(haystack, needles)
    if not haystack then return false end
    if LayoutMap then return LayoutMap.find(haystack, needles) ~= nil end
    return haystack:lower():find(needles[1], 1, true) ~= nil
end

--- Runs a store query for each reading of the query (as typed first), without duplicates.
local function storeAll(fn, raw, variants, key)
    local out, seen = {}, {}
    local list = { raw } -- as typed (the database is not folded), then the re-readings
    for i = 2, math.min(#variants, 4) do list[#list + 1] = variants[i] end -- likely ones; fast
    for _, v in ipairs(list) do
        for _, row in ipairs(fn(v) or {}) do
            local k = key(row)
            if not seen[k] then seen[k] = true; out[#out + 1] = row end
        end
    end
    return out
end

local function when(ms)
    return os.date("%d %b %Y  %H:%M", math.floor((ms or 0) / 1000))
end

--- Builds the result rows for a query. Order: commands, contacts, apps, then every
--- matching message from every app, oldest first.
function Overview:search(text)
    local q = util.trim(text or "")
    if q == "" then return nil end
    local lq = queryVariants(q)
    local rows = {}

    -- A pasted reply from Claude: offer to install the apps marked in it (apps/kos/pasteinstall.lua)
    if q:find("unios-file:", 1, true) then
        table.insert(rows, {
            title = _("App installer"), body = _("Install the apps in this paste"), bold = true,
            callback = function()
                self:hide()
                UIManager:nextTick(function()
                    local installer = require("pluginloader"):getPluginInstance("appinstaller")
                    if installer then installer.installFromText(q)
                    else UIManager:show(InfoMessage:new{ text = _("The App installer is not loaded.") }) end
                end)
            end,
        })
        return rows
    end

    -- A long paste without marked files is probably a chat: offer to turn it into an app (apps/kos/chattoapp.lua)
    if #q > 200 then
        table.insert(rows, {
            title = _("App installer"), body = _("Make an app from this chat"), bold = true,
            callback = function()
                self:hide()
                UIManager:nextTick(function()
                    local installer = require("pluginloader"):getPluginInstance("appinstaller")
                    if installer then installer.appFromChat(q)
                    else UIManager:show(InfoMessage:new{ text = _("The App installer is not loaded.") }) end
                end)
            end,
        })
    end

    for _i, cmd in ipairs(self:commands()) do
        if contains(cmd.label, lq) then
            table.insert(rows, { title = _("Overview"), body = cmd.label, callback = cmd.run })
        end
    end

    local contacts = self.store and storeAll(function(v) return self.store:contacts(v) end, q, lq,
        function(c) return (c.name or "") .. "\0" .. (c.phones or "") end) or {}
    for _i, c in ipairs(contacts) do
        table.insert(rows, {
            title = c.phones ~= "" and c.phones or _("Contact"),
            body = c.name,
            bold = true,
            callback = function()
                -- narrow the search to exactly this person
                self.screen.input:setText(c.name)
                self.screen:scheduleSearch()
            end,
        })
    end

    for _i, app in ipairs(self.apps or {}) do
        if contains(app.label, lq) then
            table.insert(rows, {
                title = _("App"), body = app.label,
                callback = function() Bridge.launchApp(app.package) end,
            })
        end
    end

    for _i, app in ipairs(self.layout.koreaderApps) do
        if contains(app.label, lq) then
            table.insert(rows, {
                title = _("App"), body = app.label,
                callback = function() self:runKoreaderApp(app) end,
            })
        end
    end

    -- On-demand Google Colab / Local Gemma AI chat directly from the main search bar
    table.insert(rows, {
        title = _("Colab AI · colab.research.google.com"),
        body = string.format(_("Ask AI: \"%s\""), q),
        bold = (#rows == 0),
        callback = function()
            self:hide()
            UIManager:nextTick(function()
                local Event = require("ui/event")
                UIManager:broadcastEvent(Event:new("AskColabAI", q))
            end)
        end,
    })

    local messages = self.store and storeAll(function(v) return self.store:messages(v) end, q, lq,
        function(m) return m.id or ((m.app or "") .. (m.time or 0) .. (m.body or "")) end) or {}
    table.sort(messages, function(a, b) return (a.time or 0) < (b.time or 0) end) -- oldest first
    for _i, m in ipairs(messages) do
        table.insert(rows, {
            title = string.format("%s  ·  %s  ·  %s", m.app, m.conversation, when(m.time)),
            body = string.format("%s: %s", m.outgoing and _("me") or m.sender, m.body),
            callback = function()
                if not self.status.navigator then
                    UIManager:show(InfoMessage:new{
                        text = _("Opening the chat. To land on this exact message, turn on \"Overview go to message\" in Accessibility settings."),
                        timeout = 4,
                    })
                end
                Bridge.openOriginal(m.id)
            end,
        })
    end

    if Bridge.isAndroid() and not (self.status.listener and self.status.contacts and self.status.sms) then
        table.insert(rows, {
            title = _("Overview"),
            body = _("Some message sources are off. Tap to turn them on."),
            callback = function() self:showSetup() end,
        })
    end
    return rows
end

function Overview:commands()
    return {
        { label = _("Explorer"), run = function() self:hide() end },
        { label = _("Google Drive (Q Workspace)"), run = function()
            self:hide()
            UIManager:nextTick(function()
                UIManager:broadcastEvent(require("ui/event"):new("ShowKosGDrive"))
            end)
        end },
        { label = _("Colab AI chat (colab.research.google.com)"), run = function()
            self:hide()
            UIManager:nextTick(function()
                UIManager:broadcastEvent(require("ui/event"):new("ShowColabAI"))
            end)
        end },
        { label = _("Paste app: install from the clipboard (copied Claude reply)"), run = function()
            self:hide()
            UIManager:nextTick(function()
                local installer = require("pluginloader"):getPluginInstance("appinstaller")
                if installer then installer.installFromClipboard()
                else UIManager:show(InfoMessage:new{ text = _("The App installer is not loaded.") }) end
            end)
        end },
        { label = _("Lock screen (ambient rotating status)"), run = function()
            local ok_ow, OledWear = pcall(require, "apps/kos/oledwear")
            if ok_ow and OledWear then
                OledWear.state.mode = "ambient_lock"
                if self.screen then self.screen:clear() end
            end
        end },
        { label = _("Lock screen (pure black OLED)"), run = function()
            local ok_ow, OledWear = pcall(require, "apps/kos/oledwear")
            if ok_ow and OledWear then
                OledWear.state.mode = "black_lock"
                if self.screen then self.screen:clear() end
            end
        end },
        { label = _("Wallpaper"), run = function() self:chooseWallpaper() end },
        { label = _("Overview setup"), run = function() self:showSetup() end },
    }
end

function Overview:showSetup()
    self.status = Bridge.status()
    local function mark(on) return on and "✓  " or "✗  " end
    local dialog
    dialog = ButtonDialog:new{
        title = _("Overview message sources"),
        buttons = {
            {{ text = mark(self.status.listener) .. _("Messages from apps (notification access)"),
               callback = function() UIManager:close(dialog); Bridge.openSetup("listener") end }},
            {{ text = mark(self.status.contacts and self.status.sms) .. _("Contacts and SMS history"),
               callback = function() UIManager:close(dialog); Bridge.openSetup("permissions") end }},
            {{ text = mark(self.status.navigator) .. _("Go to the original message (accessibility)"),
               callback = function() UIManager:close(dialog); Bridge.openSetup("navigator") end }},
        },
    }
    UIManager:show(dialog)
end

function Overview:chooseWallpaper()
    local PathChooser = require("ui/widget/pathchooser")
    UIManager:show(PathChooser:new{
        select_directory = false,
        path = G_reader_settings:readSetting("home_dir") or require("datastorage"):getDataDir(),
        file_filter = function(file)
            local ext = util.getFileNameSuffix(file):lower()
            return ext == "png" or ext == "jpg" or ext == "jpeg" or ext == "webp" or ext == "gif"
        end,
        onConfirm = function(path)
            G_reader_settings:saveSetting("overview_wallpaper", path)
            if self.screen then self.screen:layout() end
        end,
    })
end

function Overview:addToMainMenu(menu_items)
    menu_items.overview = {
        text = _("Overview home screen"),
        sorting_hint = "tools",
        sub_item_table = {
            { text = _("Show Overview"), callback = function() self:show() end },
            {
                text = _("Show Overview when KOReader opens"),
                enabled_func = function() return not G_reader_settings:nilOrTrue("kos_win_look") end,
                checked_func = function() return self:isEnabledAsHome() end,
                callback = function() G_reader_settings:flipNilOrTrue("overview_as_home") end,
            },
            { text = _("Wallpaper"), callback = function() self:chooseWallpaper() end },
            { text = _("Message sources"), callback = function() self:showSetup() end },
        },
    }
end

function Overview:onCloseWidget()
    if self.store then
        self.store:close()
        self.store = nil
    end
end

return Overview
