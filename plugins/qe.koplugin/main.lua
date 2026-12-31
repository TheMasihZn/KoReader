-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[
Q entanglement (qe) plugin for KOReader.

Nothing happens until the reader ticks "Join Q entanglement on this device". Then, under Tools:
  * Share clipboard          - keeps KOReader's clipboard and the hub's shared clipboard in step
  * Send / Get clipboard now - one-off copy to or from the hub
  * Hub status               - asks the hub who it is
  * Hub address / Token      - where the hub is (default: this device, http://127.0.0.1:7302)

The hub is qe's hub.js (Termux, a PC, or the Q os container). A hub on another device needs that
device's token (`qe token` there); a hub on this device does not.
]]

local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local JSON = require("json")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local http = require("socket.http")
local logger = require("logger")
local ltn12 = require("ltn12")
local socketutil = require("socketutil")
local _ = require("gettext")
local T = require("ffi/util").template

local QE = WidgetContainer:extend{
    name = "qe",
    is_doc_only = false,
}

local DEFAULT_HUB = "http://127.0.0.1:7302"
local CLIP_EVERY = 3 -- seconds between clipboard checks while sharing
local CLIP_MAX_BACKOFF = 60 -- after failures the wait doubles up to this, so an unreachable hub never stalls reading

local function setting(key, default)
    local value = G_reader_settings:readSetting("qe_" .. key)
    if value == nil then return default end
    return value
end
local function save(key, value) G_reader_settings:saveSetting("qe_" .. key, value) end

--- One request to the hub. Returns the decoded JSON body, or nil and an error message.
--- `quick` uses short timeouts, for the background tick that runs on the UI thread.
local function request(method, path, body, quick)
    local chunks = {}
    local headers = { ["X-Q-From"] = "koreader-" .. (Device.model or "device") }
    local token = setting("token", "")
    if token ~= "" then headers["X-Q-Token"] = token end
    if body then headers["Content-Length"] = tostring(#body) end
    if quick then socketutil:set_timeout(1, 3) else socketutil:set_timeout(5, 10) end
    local _, code, _, status = http.request{
        url = setting("hub", DEFAULT_HUB) .. path,
        method = method,
        headers = headers,
        source = body and ltn12.source.string(body) or nil,
        sink = socketutil.table_sink(chunks),
    }
    socketutil:reset_timeout()
    if code ~= 200 then
        return nil, tostring(status or code)
    end
    local ok, data = pcall(JSON.decode, table.concat(chunks))
    if not ok then return nil, "bad reply from hub" end
    return data
end

function QE:init()
    self.ui.menu:registerToMainMenu(self)
    self.last_local = nil
    self.last_ts = 0
    self.delay = CLIP_EVERY
    self.tick = function() self:syncClipboard() end
    if setting("joined", false) and setting("clip", false) then
        UIManager:scheduleIn(CLIP_EVERY, self.tick)
    end
end

function QE:onCloseWidget()
    UIManager:unschedule(self.tick)
end

--- Local change wins and is sent; otherwise a newer shared clipboard is taken. Quiet on errors,
--- and backs off while the hub is unreachable.
function QE:syncClipboard()
    local text = Device.input.getClipboardText() or ""
    if self.last_local == nil then self.last_local = text end
    local clip, err
    if text ~= self.last_local then
        clip, err = request("POST", "/clip", text, true)
        if clip then
            self.last_ts = clip.ts or self.last_ts
            self.last_local = text
        end
    else
        clip, err = request("GET", "/clip", nil, true)
        if clip and (clip.ts or 0) > self.last_ts then
            self.last_ts = clip.ts
            if clip.text ~= text then
                Device.input.setClipboardText(clip.text)
                self.last_local = clip.text
            end
        end
    end
    if clip then
        self.delay = CLIP_EVERY
    else
        logger.dbg("qe: clipboard sync:", err)
        self.delay = math.min(self.delay * 2, CLIP_MAX_BACKOFF)
    end
    if setting("joined", false) and setting("clip", false) then
        UIManager:scheduleIn(self.delay, self.tick)
    end
end

local function notify(text) UIManager:show(InfoMessage:new{ text = text, timeout = 3 }) end

function QE:editSetting(key, title, default, hint)
    local dialog
    dialog = InputDialog:new{
        title = title,
        input = setting(key, default),
        input_hint = hint,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                save(key, dialog:getInputText())
                UIManager:close(dialog)
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function QE:addToMainMenu(menu_items)
    local joined = function() return setting("joined", false) end
    menu_items.qe = {
        text = _("Q entanglement"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Join Q entanglement on this device"),
                help_text = _("Lets KOReader share its clipboard with your other devices through the qe hub. Nothing is shared until this is ticked."),
                checked_func = joined,
                callback = function()
                    save("joined", not joined())
                    if not joined() then UIManager:unschedule(self.tick) end
                end,
                separator = true,
            },
            {
                text = _("Share clipboard"),
                enabled_func = joined,
                checked_func = function() return setting("clip", false) end,
                callback = function()
                    save("clip", not setting("clip", false))
                    UIManager:unschedule(self.tick)
                    self.delay = CLIP_EVERY
                    if setting("clip", false) then UIManager:scheduleIn(1, self.tick) end
                end,
            },
            {
                text = _("Send clipboard now"),
                enabled_func = joined,
                callback = function()
                    local clip, err = request("POST", "/clip", Device.input.getClipboardText() or "")
                    notify(clip and _("Clipboard shared.") or T(_("Could not reach the hub: %1"), err))
                end,
            },
            {
                text = _("Get shared clipboard"),
                enabled_func = joined,
                callback = function()
                    local clip, err = request("GET", "/clip")
                    if not clip then return notify(T(_("Could not reach the hub: %1"), err)) end
                    Device.input.setClipboardText(clip.text or "")
                    notify(T(_("Copied from %1."), clip.from ~= "" and clip.from or _("the hub")))
                end,
                separator = true,
            },
            {
                text = _("Hub status"),
                enabled_func = joined,
                callback = function()
                    local hello, err = request("GET", "/hello")
                    notify(hello and T(_("Connected to %1 (qe %2)."), hello.name, hello.version)
                        or T(_("Could not reach the hub: %1"), err))
                end,
            },
            {
                text_func = function() return T(_("Hub address: %1"), setting("hub", DEFAULT_HUB)) end,
                keep_menu_open = true,
                callback = function() self:editSetting("hub", _("qe hub address"), DEFAULT_HUB, DEFAULT_HUB) end,
            },
            {
                text = _("Token for a hub on another device"),
                keep_menu_open = true,
                callback = function() self:editSetting("token", _("Token (run: qe token on the hub's device)"), "", "") end,
            },
        },
    }
end

return QE
