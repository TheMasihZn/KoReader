-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Error inbox app. The model and the file format are in frontend/apps/kos/errorinbox.lua.

What it does:
  1. Catches errors: a Lua error raised while a tap or any other event is handled (UIManager:sendEvent
     and broadcastEvent) is written to the inbox and shown in a message, instead of taking KOReader
     down. Errors reported to apps/kos/debugger (app start-up) go in too. Switch: Quick settings >
     Error inbox (service "error_capture").
  2. Reads in, on start and on resume: KOReader's crash.log (only what is new) and every file dropped
     into Q/errors/shared/ (Android Share writes there; a file manager works too).
  3. "Give me the errors": one prompt with every error not handed over yet, copied to the clipboard.
     The errors are then marked delivered (a marker line; nothing is deleted).
]]

local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local ErrorInbox = require("apps/kos/errorinbox")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local unpack = unpack or table.unpack -- luacheck: ignore
local ok_sv, Services = pcall(require, "apps/kos/services")

local function capturing()
    return not ok_sv or Services.enabled("error_capture")
end

local function deviceName()
    local model = Device.model or (Device.isAndroid and Device:isAndroid() and "Android") or "device"
    return tostring(model)
end

-- 1. catch errors -----------------------------------------------------------------------------------

local showing_error = false

local function report(source, err)
    local text = tostring(err)
    local n = ErrorInbox.add{ source = source, text = text, device = deviceName() }
    logger.err("ErrorInbox #" .. tostring(n), source, text)
    if require("apps/kos/executor").failed(source, text) then return end
    if showing_error then return end
    showing_error = true
    UIManager:nextTick(function()
        UIManager:show(InfoMessage:new{
            text = T(_("Error #%1 caught and saved to the Error inbox.\n\n%2"), n, text:sub(1, 400)),
            dismiss_callback = function() showing_error = false end,
        })
    end)
end

local function installHooks()
    if UIManager._kos_errorinbox_hooked then return end
    UIManager._kos_errorinbox_hooked = true
    for _i, name in ipairs{ "sendEvent", "broadcastEvent" } do
        local orig = UIManager[name]
        UIManager[name] = function(self, event, ...)
            if not capturing() then return orig(self, event, ...) end
            local args = { n = select("#", ...), ... }
            local ok, res = xpcall(function()
                return orig(self, event, unpack(args, 1, args.n))
            end, debug.traceback)
            if ok then return res end
            report("event:" .. tostring(event and event.handler or "?"), res)
            return true
        end
    end
    -- a timer, a painting or a server's answer: the main loop goes on with the next one
    -- a window that fails twice in a row while it is painted is closed; the lowest one stays
    local broken
    local repaint = UIManager._repaint
    UIManager._repaint = function(self) -- an error goes on to the caller: who forces a painting may expect one (apps/kos/lastframe.lua)
        self._painting = nil
        repaint(self)
        self._painting, broken = nil, nil
    end
    local handleInput = UIManager.handleInput
    UIManager.handleInput = function(self)
        if not capturing() then return handleInput(self) end
        self._painting = nil
        local ok, err = xpcall(handleInput, debug.traceback, self)
        if ok then return end
        local widget = self._painting
        local again = widget ~= nil and widget == broken
        broken, self._painting = widget, nil
        report(widget and "painting" or "loop", err)
        pcall(function() require("apps/kos/modules").trouble(err) end)
        if again and self._window_stack[1] and widget ~= self._window_stack[1].widget then pcall(self.close, self, widget) end
    end
    local ok_dbg, Debugger = pcall(require, "apps/kos/debugger")
    if ok_dbg and Debugger.failed and not Debugger._kos_errorinbox_hooked then
        Debugger._kos_errorinbox_hooked = true
        local failed = Debugger.failed
        Debugger.failed = function(id, err)
            pcall(ErrorInbox.add, { source = "app start: " .. tostring(id), text = tostring(err), device = deviceName() })
            return failed(id, err)
        end
    end
end

-- 2. read in crash.log and shared files ------------------------------------------------------------

local function importAll()
    local imported = 0
    local ok, n = pcall(ErrorInbox.importShared)
    if ok then imported = imported + n else logger.warn("ErrorInbox shared:", n) end
    local state = { size = G_reader_settings:readSetting("kos_errorinbox_crashlog_size") }
    local ok2, num = pcall(ErrorInbox.importCrashLog, DataStorage:getDataDir() .. "/crash.log", state)
    if ok2 then
        if num then imported = imported + 1 end
        G_reader_settings:saveSetting("kos_errorinbox_crashlog_size", state.size)
    else
        logger.warn("ErrorInbox crash.log:", num)
    end
    return imported
end

-- the app ---------------------------------------------------------------------------------------------

local Plugin = WidgetContainer:extend{
    name = "errorinbox",
    is_doc_only = false,
}

function Plugin:init()
    installHooks()
    UIManager:nextTick(importAll)
    self:onDispatcherRegisterActions()
    if self.ui and self.ui.menu then self.ui.menu:registerToMainMenu(self) end
end

function Plugin:onResume()
    UIManager:nextTick(importAll)
end

function Plugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("errorinbox_prompt",
        { category = "none", event = "ErrorInboxPrompt", title = _("Error inbox: give me the errors"), general = true })
    Dispatcher:registerAction("errorinbox_add",
        { category = "none", event = "ErrorInboxAdd", title = _("Error inbox: add an error"), general = true })
end

--- "Give me the errors": one prompt, copied, then marked delivered.
function Plugin:onErrorInboxPrompt()
    importAll()
    local pending = ErrorInbox.pending()
    if #pending == 0 then
        UIManager:show(InfoMessage:new{ text = _("No new errors. Everything was handed over already."), timeout = 3 })
        return true
    end
    local prompt = ErrorInbox.prompt(pending)
    if Device.input and Device.input.setClipboardText then Device.input.setClipboardText(prompt) end
    ErrorInbox.markDelivered(pending[#pending].n)
    UIManager:show(TextViewer:new{
        title = T(_("%1 errors — copied to the clipboard"), #pending),
        text = prompt,
    })
    return true
end

function Plugin:onErrorInboxAdd()
    local dialog
    dialog = InputDialog:new{
        title = _("Add an error"),
        input_hint = _("Paste the error, or say what went wrong and where you tapped"),
        allow_newline = true,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                local text = dialog:getInputText()
                UIManager:close(dialog)
                if text and text:match("%S") then
                    local n = ErrorInbox.add{ source = "by hand", text = text, device = deviceName() }
                    UIManager:show(InfoMessage:new{ text = T(_("Saved as error #%1."), n), timeout = 2 })
                end
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
    return true
end

function Plugin:showPending()
    importAll()
    local pending = ErrorInbox.pending()
    local text = ErrorInbox.prompt(pending) or _("No new errors.")
    UIManager:show(TextViewer:new{ title = T(_("Error inbox: %1 not handed over"), #pending), text = text })
end

function Plugin:launchApp()
    importAll()
    local window
    local function again() if window then (window.moved_to or window):refresh() end end
    window = require("apps/kos/listwindow").text{
        title = _("Error inbox"),
        subtitle = T(_("%1 not handed over"), #ErrorInbox.pending()),
        text = function() return ErrorInbox.prompt(ErrorInbox.pending()) or _("No new errors.") end,
        buttons = {{
            { text = _("Copy and mark handed over"), callback = function() self:onErrorInboxPrompt() again() end },
            { text = _("Add…"), callback = function() self:onErrorInboxAdd() end },
            { text = _("Chronicle"), callback = function()
                UIManager:show(TextViewer:new{ title = _("Chronicle of signals"), text = require("apps/kos/executor").report() })
            end },
            { text = _("Refresh"), callback = function() importAll() again() end },
        }},
    }
end

function Plugin:addToMainMenu(menu_items)
    menu_items.errorinbox = {
        text = _("Error inbox"),
        sorting_hint = "tools",
        sub_item_table = {
            { text = _("Give me the errors (copy one prompt)"), callback = function() self:onErrorInboxPrompt() end },
            { text = _("Show errors not handed over"), callback = function() self:showPending() end },
            { text = _("Add an error by hand…"), callback = function() self:onErrorInboxAdd() end },
            { text = _("Read in crash.log and shared files now"), callback = function()
                local n = importAll()
                UIManager:show(InfoMessage:new{ text = T(_("%1 new items read in."), n), timeout = 2 })
            end },
            { text = _("How to send errors here"), keep_menu_open = true, callback = function()
                UIManager:show(InfoMessage:new{ text = T(_([[Three ways:
1. Errors while you tap are caught by themselves (switch: Quick settings > Error inbox).
2. Share a screenshot, text or log to this app, or put a file into:
%1
3. Error inbox > Add an error by hand.

Then: Error inbox > Give me the errors. One prompt is copied; paste it to Claude or Gemini.

All of it is kept in %2 (nothing is deleted).]]), ErrorInbox.sharedDir(), ErrorInbox.path()) })
            end },
        },
    }
end

return Plugin
