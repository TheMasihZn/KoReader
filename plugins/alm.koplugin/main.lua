--[[--
ALM: a small client for an OpenAI-compatible chat endpoint.

Ways in:
  * menu: Tools > ALM
  * gestures: the "ALM: ask" and "ALM: new conversation" actions
  * terminal emulator: `ko alm <question>` (see terminal.koplugin/ko)
  * any plugin: UIManager:broadcastEvent(Event:new("AlmAsk", text))

@module koplugin.alm
--]]

local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local JSON = require("json")
local LocalModel = require("apps/kos/localmodel")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local DEFAULT_ENDPOINT = LocalModel.ENDPOINT -- the model inside the APK
local DEFAULT_MODEL = "local"
local LOCAL_HISTORY = 8 -- messages of the conversation sent along; the local model remembers 4096 tokens

local Alm = WidgetContainer:extend{
    name = "alm",
    is_doc_only = false,
}

-- Shared by every ALM instance (reader and file manager), so the
-- conversation survives switching between them.
local conversation = {}

function Alm:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    self:onKosServiceLlmChanged()
end

function Alm:isLocal()
    return self:getSetting("alm_endpoint", DEFAULT_ENDPOINT) == LocalModel.ENDPOINT
end

-- The model on this phone runs while the LLM switch is on and ALM asks it (not another server).
function Alm:onKosServiceLlmChanged()
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if self:isLocal() and not (ok_sv and not Services.enabled("llm")) then
        LocalModel.start()
    else
        LocalModel.stop()
    end
    return false
end

function Alm:onDispatcherRegisterActions()
    Dispatcher:registerAction("alm_ask",
        { category = "none", event = "AlmAsk", title = _("ALM: ask"), general = true })
    Dispatcher:registerAction("alm_reset",
        { category = "none", event = "AlmReset", title = _("ALM: new conversation"), general = true, separator = true })
end

function Alm:getSetting(key, default)
    local value = G_reader_settings:readSetting(key)
    if value == nil or value == "" then return default end
    return value
end

function Alm:addToMainMenu(menu_items)
    menu_items.alm = {
        text = _("ALM"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Ask…"),
                callback = function() self:onAlmAsk() end,
            },
            {
                text = _("New conversation"),
                callback = function() self:onAlmReset() end,
                separator = true,
            },
            self:settingItem(_("Server address"), "alm_endpoint", DEFAULT_ENDPOINT),
            self:settingItem(_("Model"), "alm_model", DEFAULT_MODEL),
            self:settingItem(_("API key (optional)"), "alm_api_key", "", true),
            self:settingItem(_("System prompt (optional)"), "alm_system_prompt", ""),
        },
    }
end

function Alm:settingItem(title, key, default, secret)
    return {
        text_func = function()
            local value = self:getSetting(key, default)
            if secret and value ~= "" then value = "••••" end
            return value ~= "" and T("%1: %2", title, value) or title
        end,
        keep_menu_open = true,
        callback = function(touchmenu_instance)
            local dialog
            dialog = InputDialog:new{
                title = title,
                input = self:getSetting(key, default),
                buttons = {{
                    { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
                    { text = _("Default"), callback = function()
                        G_reader_settings:delSetting(key)
                        self:onKosServiceLlmChanged()
                        UIManager:close(dialog)
                        if touchmenu_instance then touchmenu_instance:updateItems() end
                    end },
                    { text = _("Save"), is_enter_default = true, callback = function()
                        G_reader_settings:saveSetting(key, dialog:getInputText())
                        self:onKosServiceLlmChanged()
                        UIManager:close(dialog)
                        if touchmenu_instance then touchmenu_instance:updateItems() end
                    end },
                }},
            }
            UIManager:show(dialog)
            dialog:onShowKeyboard()
        end,
    }
end

function Alm:onAlmReset()
    conversation = {}
    UIManager:show(InfoMessage:new{ text = _("ALM: new conversation"), timeout = 2 })
    return true
end

-- With text: ask right away. Without: open an input box.
function Alm:onAlmAsk(text)
    if type(text) == "string" and text ~= "" then
        self:ask(text)
        return true
    end
    local dialog
    dialog = InputDialog:new{
        title = _("Ask ALM"),
        allow_newline = true,
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Ask"), is_enter_default = true, callback = function()
                local question = dialog:getInputText()
                UIManager:close(dialog)
                if question ~= "" then self:ask(question) end
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
    return true
end

function Alm:ask(question)
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if ok_sv and not Services.enabled("llm") then
        UIManager:show(InfoMessage:new{ text = _("The LLM is switched off in Quick settings.") })
        return
    end
    if self:isLocal() then
        local wait_text = LocalModel.waitText()
        LocalModel.start() -- also after Android ended it in the background
        if wait_text then
            UIManager:show(InfoMessage:new{ text = wait_text })
            return
        end
    end
    local waiting = InfoMessage:new{ text = _("ALM is thinking…") }
    UIManager:show(waiting)
    UIManager:forceRePaint()
    UIManager:nextTick(function()
        local answer, err = self:request(question)
        UIManager:close(waiting)
        if not answer then
            UIManager:show(InfoMessage:new{ text = T(_("ALM: %1"), err or _("no answer")) })
            return
        end
        self:showAnswer(question, answer)
    end)
end

function Alm:buildMessages(question)
    local messages = {}
    local system_prompt = self:getSetting("alm_system_prompt", "")
    if system_prompt ~= "" then
        table.insert(messages, { role = "system", content = system_prompt })
    end
    -- an even number, so what is sent still starts with a question
    local first = self:isLocal() and math.max(1, #conversation - LOCAL_HISTORY + 1) or 1
    for i = first, #conversation do
        table.insert(messages, conversation[i])
    end
    table.insert(messages, { role = "user", content = question })
    return messages
end

function Alm:request(question)
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socket = require("socket")
    local socketutil = require("socketutil")

    local endpoint = self:getSetting("alm_endpoint", DEFAULT_ENDPOINT)
    local body = JSON.encode({
        model = self:getSetting("alm_model", DEFAULT_MODEL),
        messages = self:buildMessages(question),
        stream = false,
        max_tokens = self:isLocal() and LocalModel.MAX_TOKENS or nil,
    })
    local headers = {
        ["Content-Type"] = "application/json",
        ["Content-Length"] = tostring(#body),
    }
    local key = self:getSetting("alm_api_key", "")
    if key ~= "" then headers["Authorization"] = "Bearer " .. key end

    local sink = {}
    socketutil:set_timeout(10, 180)
    -- returns code, headers, status line
    local response = { socket.skip(1, http.request{
        url = endpoint,
        method = "POST",
        headers = headers,
        source = ltn12.source.string(body),
        sink = ltn12.sink.table(sink),
    }) }
    socketutil:reset_timeout()
    local code, status = response[1], response[3]

    if code ~= 200 then
        logger.warn("ALM: request failed", code, status)
        return nil, T(_("server answered %1"), status or code or "nothing")
    end
    local ok, data = pcall(JSON.decode, table.concat(sink))
    local answer = ok and type(data) == "table" and data.choices and data.choices[1]
        and data.choices[1].message and data.choices[1].message.content
    if type(answer) ~= "string" then
        return nil, _("could not read the answer")
    end
    table.insert(conversation, { role = "user", content = question })
    table.insert(conversation, { role = "assistant", content = answer })
    return answer
end

function Alm:showAnswer(question, answer)
    local viewer
    viewer = TextViewer:new{
        title = question,
        text = answer,
        buttons_table = {{
            { text = _("New conversation"), callback = function()
                UIManager:close(viewer)
                self:onAlmReset()
            end },
            { text = _("Read aloud"), callback = function()
                if not require("apps/kos/speech").say(answer) then
                    UIManager:show(InfoMessage:new{ text = _("This device has no speech engine.") })
                end
            end },
            { text = _("Follow up"), callback = function()
                UIManager:close(viewer)
                self:onAlmAsk()
            end },
            { text = _("Close"), callback = function() UIManager:close(viewer) end },
        }},
    }
    UIManager:show(viewer)
end

return Alm
