-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS Shell Bridge plugin (`plugins/privbridge.koplugin`).

Exposes `:privbridge` (`apps/kos/privshell.lua`) as a first-class UniOS app, menu entry,
and Dispatcher actions:
  - Open the native Android pairing & uid-2000 shell activity (`ShellBridgeActivity`).
  - Inspect live bridge status (`unios_privd` daemon, paired RSA key, `WRITE_SECURE_SETTINGS`).
  - Self-grant `WRITE_SECURE_SETTINGS` in one tap once paired.
  - Run shell-level (`uid 2000`) commands directly from inside UniOS.
]]

local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local PrivShell = require("apps/kos/privshell")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local Plugin = WidgetContainer:extend{
    name = "privbridge",
    is_doc_only = false,
}

function Plugin:init()
    self:onDispatcherRegisterActions()
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end
end

function Plugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_shell_bridge", {
        category = "none",
        event = "ShowShellBridge",
        title = _("Shell bridge: status & uid-2000 console"),
        general = true,
    })
    Dispatcher:registerAction("privshell_grant_permissions", {
        category = "none",
        event = "PrivShellGrantPermissions",
        title = _("Shell bridge: self-grant WRITE_SECURE_SETTINGS"),
        general = true,
    })
end

function Plugin:formatStatusText()
    local st = PrivShell.status()
    return table.concat({
        T(_("Package: %1"), PrivShell.packageName()),
        T(_("uid-2000 daemon: %1 (%2)"), st.daemon and _("ACTIVE") or _("INACTIVE"), st.daemon_info),
        T(_("WRITE_SECURE_SETTINGS: %1"), st.write_secure_settings and _("GRANTED") or _("NOT GRANTED")),
        T(_("Paired ADB RSA key: %1"), st.paired and _("READY") or _("NOT PAIRED YET")),
        T(_("Last wireless ADB port: %1"), st.connect_port > 0 and tostring(st.connect_port) or _("auto mDNS")),
        "",
        _("USB one-liner bootstrap (optional without Wi-Fi):"),
        "adb shell sh " .. tostring(st.usb_script),
    }, "\n")
end

function Plugin:onShowShellBridge()
    if PrivShell.openBridge() then
        return true
    end
    UIManager:show(TextViewer:new{
        title = _("UniOS Shell Bridge"),
        text = self:formatStatusText(),
    })
    return true
end

function Plugin:onPrivShellGrantPermissions()
    local res = PrivShell.grantSelf()
    local st = PrivShell.status()
    local msg = T(_("Self-grant result: exit=%1 [%2]\nWRITE_SECURE_SETTINGS: %3\n\n%4"),
        tostring(res.exit_code),
        tostring(res.backend),
        st.write_secure_settings and _("GRANTED") or _("NOT GRANTED"),
        tostring(res.output or ""))
    UIManager:show(InfoMessage:new{ text = msg })
    return true
end

--- @param show optional function(text): where the output goes (default: a text viewer)
function Plugin:promptRunCommand(show)
    local dialog
    dialog = InputDialog:new{
        title = _("Run command as uid 2000 (shell)"),
        input = "id && settings get global adb_wifi_enabled",
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Pairing UI"), callback = function()
                UIManager:close(dialog)
                PrivShell.openBridge()
            end },
            { text = _("Run"), is_enter_default = true, callback = function()
                local cmd = dialog:getInputText()
                UIManager:close(dialog)
                if cmd and cmd:match("%S") then
                    local res = PrivShell.exec(cmd)
                    local text = "$ " .. cmd .. "\n\n" .. tostring(res.output or "")
                    if show then
                        show(text .. "\n" .. T(_("uid-2000 [%1] exit=%2"), tostring(res.backend), tostring(res.exit_code)))
                        return
                    end
                    UIManager:show(TextViewer:new{
                        title = T(_("uid-2000 [%1] exit=%2"), tostring(res.backend), tostring(res.exit_code)),
                        text = text,
                    })
                end
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Plugin:launchApp()
    local text = self:formatStatusText()
    local window
    local function show(output)
        text = text .. "\n\n" .. output
        if window then (window.moved_to or window):refresh() end
    end
    window = require("apps/kos/listwindow").text{
        title = _("Shell bridge"),
        text = function() return text end,
        monospace = true,
        buttons = {{
            { text = _("Run…"), callback = function() self:promptRunCommand(show) end },
            { text = _("Pairing"), callback = function() PrivShell.openBridge() end },
            { text = _("Clear"), callback = function() text = "" show(self:formatStatusText()) end },
        }},
    }
end

function Plugin:addToMainMenu(menu_items)
    menu_items.privbridge = {
        text = _("Shell bridge (uid 2000)"),
        sorting_hint = "tools",
        sub_item_table = {
            { text = _("Open pairing & bridge screen"), callback = function() self:onShowShellBridge() end },
            { text = _("Run shell command (uid 2000)…"), callback = function() self:promptRunCommand() end },
            { text = _("Self-grant WRITE_SECURE_SETTINGS now"), callback = function() self:onPrivShellGrantPermissions() end },
            { text = _("Bridge status"), keep_menu_open = true, callback = function()
                UIManager:show(TextViewer:new{
                    title = _("UniOS Shell Bridge Status"),
                    text = self:formatStatusText(),
                })
            end },
        },
    }
end

return Plugin
