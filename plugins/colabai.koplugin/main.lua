--[[--
Colab AI: on-demand Google Colab (https://colab.research.google.com/) AI chats
directly from the main Overview search bar, plus an embedded 127.0.0.1 HTTP server
for hosting LLM-generated micro-apps in Q/microapps/ with append-only JSONL logging.
]]

local AppWindow = require("apps/kos/appwindow")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local ColabAI = require("apps/kos/colabai")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local Plugin = WidgetContainer:extend{
    name = "colabai",
    is_doc_only = false,
}

-- Shared session state across FileManager / ReaderUI
local State = {
    session_id = "colab-" .. os.date("%Y%m%d-%H%M%S"),
    messages = {},     -- { { role = "user"|"assistant"|"system", content = "..." }, ... }
    busy = false,
    win = nil,
    http_server = nil,
    http_port = ColabAI.DEFAULT_MICROAPP_PORT,
}

---------------------------------------------------------------- Q storage & append-only log

local function qRoot()
    local saved = G_reader_settings and G_reader_settings:readSetting("q_root")
    if type(saved) == "string" and saved ~= "" then return saved end
    return "/sdcard/Q"
end

local function ensureDir(path)
    if lfs.attributes(path, "mode") == "directory" then return true end
    local cur = ""
    for part in path:gmatch("[^/]+") do
        cur = cur .. "/" .. part
        if lfs.attributes(cur, "mode") ~= "directory" then
            lfs.mkdir(cur)
        end
    end
    return lfs.attributes(path, "mode") == "directory"
end

local function appendLog(role, content, mode, model)
    local dir = qRoot() .. "/ai"
    ensureDir(dir)
    local f = io.open(dir .. "/memory.jsonl", "ab")
    if not f then return end
    local dev_id = (G_reader_settings and G_reader_settings:readSetting("q_device_id")) or Device.model or "koreader"
    f:write(ColabAI.formatLogLine{
        device = dev_id,
        session = State.session_id,
        mode = mode,
        model = model,
        role = role,
        content = content,
    } .. "\n")
    f:close()
end

local function loadSharedMemory()
    local f = io.open(qRoot() .. "/ai/memory.jsonl", "rb")
    if not f then return {} end
    local raw = f:read("*a")
    f:close()
    return ColabAI.parseSharedMemory(raw, 24)
end

local function listLocalModels()
    local dir = qRoot() .. "/ai/models"
    ensureDir(dir)
    local out = {}
    if lfs.attributes(dir, "mode") == "directory" then
        for entry in lfs.dir(dir) do
            if entry:lower():match("%.gguf$") then
                out[#out + 1] = entry
            end
        end
    end
    table.sort(out)
    return out
end

local function exportNotebook()
    local dir = qRoot() .. "/colab"
    ensureDir(dir)
    local path = dir .. "/KOReader_OS_Colab_AI.ipynb"
    local f, err = io.open(path, "wb")
    if not f then return nil, err end
    f:write(ColabAI.notebookJson())
    f:close()
    return path
end

---------------------------------------------------------------- settings & HTTP transport

local function config()
    local s = G_reader_settings
    return {
        endpoint = s and s:readSetting("colab_ai_url") or "",
        token    = s and s:readSetting("colab_ai_token") or "",
        model    = s and s:readSetting("colab_ai_model") or ColabAI.DEFAULT_MODEL,
        api_key  = s and s:readSetting("colab_ai_api_key") or "",
    }
end

local function sendHttpRequest(req)
    local ltn12 = require("ltn12")
    local socketutil = require("socketutil")
    local is_https = req.url:sub(1, 8) == "https://"
    local transport = is_https and require("ssl.https") or require("socket.http")
    local sink = {}
    socketutil:set_timeout(15, 45)
    local ok, code = transport.request{
        url = req.url,
        method = req.method or "POST",
        headers = req.headers,
        source = req.body and ltn12.source.string(req.body) or nil,
        sink = ltn12.sink.table(sink),
    }
    socketutil:reset_timeout()
    local raw = table.concat(sink)
    if not ok then
        return nil, tostring(code or "network error")
    end
    local num_code = tonumber(code)
    if not num_code or num_code < 200 or num_code >= 300 then
        local _r, parsed_err = ColabAI.extractReply(raw)
        return nil, string.format("HTTP %s: %s", tostring(code), tostring(parsed_err or raw:sub(1, 180)))
    end
    return ColabAI.extractReply(raw)
end

---------------------------------------------------------------- embedded 127.0.0.1 micro-app server

local function microAppFs()
    local root = qRoot() .. "/microapps"
    ensureDir(root)
    return {
        listApps = function()
            local apps = {}
            if lfs.attributes(root, "mode") == "directory" then
                for entry in lfs.dir(root) do
                    if entry ~= "." and entry ~= ".." and not entry:lower():match("%.sdr$") then
                        if lfs.attributes(root .. "/" .. entry, "mode") == "directory" then
                            apps[#apps + 1] = entry
                        end
                    end
                end
            end
            table.sort(apps)
            return apps
        end,
        readFile = function(rel)
            local f = io.open(root .. "/" .. rel, "rb")
            if not f then return nil end
            local data = f:read("*a")
            f:close()
            return data
        end,
        readLog = function()
            local f = io.open(qRoot() .. "/ai/memory.jsonl", "rb")
            if not f then return "" end
            local data = f:read("*a")
            f:close()
            return data
        end,
    }
end

function Plugin:startMicroAppServer()
    if State.http_server then return true end
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if ok_sv and not Services.enabled("colab_server") then
        return false, _("The micro-app server is switched off in Quick settings.")
    end
    local ok, socket = pcall(require, "socket")
    if not ok then return false, "LuaSocket unavailable" end
    local port = (G_reader_settings and G_reader_settings:readSetting("colab_microapp_port")) or ColabAI.DEFAULT_MICROAPP_PORT
    local server, err = socket.bind("127.0.0.1", port)
    if not server then return false, tostring(err) end
    server:settimeout(0)
    State.http_server = server
    State.http_port = port
    local fs = microAppFs()
    local function tick()
        if not State.http_server then return end
        local c = server:accept()
        if c then
            c:settimeout(1)
            local raw = c:receive(8192) or ""
            local resp = ColabAI.handleMicroAppRequest(raw, fs)
            pcall(c.send, c, resp)
            pcall(c.close, c)
        end
        UIManager:scheduleIn(0.25, tick)
    end
    UIManager:scheduleIn(0.25, tick)
    logger.info("ColabAI: micro-app HTTP server listening on 127.0.0.1:" .. tostring(port))
    return true
end

function Plugin:stopMicroAppServer()
    if State.http_server then
        pcall(State.http_server.close, State.http_server)
        State.http_server = nil
        logger.info("ColabAI: micro-app HTTP server stopped")
    end
end

---------------------------------------------------------------- plugin hooks

function Plugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_colab_ai", {
        category = "none",
        event = "ShowColabAI",
        title = _("Colab AI chat"),
        general = true,
    })
    Dispatcher:registerAction("open_google_colab", {
        category = "none",
        event = "OpenGoogleColab",
        title = _("Open Google Colab"),
        general = true,
    })
end

--- Quick settings switch: stop the server (and its polling) when it is turned off.
function Plugin:onKosServiceColabServerChanged()
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if ok_sv and not Services.enabled("colab_server") and State.http_server then
        pcall(State.http_server.close, State.http_server)
        State.http_server = nil
    end
    return false
end

function Plugin:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function Plugin:addToMainMenu(menu_items)
    menu_items.kos_colab_ai = {
        text = _("Colab AI (on-demand chat)"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

function Plugin:onShowColabAI()
    self:launchApp()
    return true
end

function Plugin:onOpenGoogleColab()
    self:openColabBrowser()
    return true
end

--- Called directly from the main Overview search bar with the user's typed query.
function Plugin:onAskColabAI(prompt)
    self:openChat(prompt)
    return true
end

function Plugin:launchApp()
    self:openChat(nil)
end

function Plugin:openColabBrowser(prompt)
    if prompt and prompt ~= "" and Device:hasClipboard() then
        pcall(Device.input.setClipboardText, prompt)
    end
    local ok, err = pcall(Device.openLink, Device, ColabAI.COLAB_URL)
    if not ok then
        UIManager:show(InfoMessage:new{
            text = T(_("Could not open browser for %1:\n%2"), ColabAI.COLAB_URL, tostring(err)),
            timeout = 3,
        })
    end
end

function Plugin:showSetup(on_done)
    local cfg = config()
    local dlg
    dlg = MultiInputDialog:new{
        title = _("Colab AI setup"),
        fields = {
            { text = cfg.endpoint, hint = _("Colab tunnel URL (https://...trycloudflare.com)") },
            { text = cfg.token, hint = _("Optional bearer token") },
            { text = cfg.model, hint = _("Model (default: gemini-2.5-flash)") },
            { text = cfg.api_key, hint = _("Optional Gemini API key (instant fallback)") },
        },
        buttons = {{
            { text = _("Cancel"), callback = function() UIManager:close(dlg) end },
            {
                text = _("Export .ipynb"),
                callback = function()
                    local path, err = exportNotebook()
                    UIManager:show(InfoMessage:new{
                        text = path
                            and T(_("Saved Colab notebook to:\n%1\nUpload/open it at %2 and Run All."), path, ColabAI.COLAB_URL)
                            or T(_("Export failed: %1"), tostring(err)),
                        timeout = 5,
                    })
                end,
            },
            {
                text = _("Save"),
                is_enter_default = true,
                callback = function()
                    local fields = dlg:getFields()
                    G_reader_settings:saveSetting("colab_ai_url", fields[1] or "")
                    G_reader_settings:saveSetting("colab_ai_token", fields[2] or "")
                    G_reader_settings:saveSetting("colab_ai_model", (fields[3] ~= "" and fields[3]) or ColabAI.DEFAULT_MODEL)
                    G_reader_settings:saveSetting("colab_ai_api_key", fields[4] or "")
                    UIManager:close(dlg)
                    if on_done then on_done() end
                end,
            },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

---------------------------------------------------------------- chat window

local function formatTranscript()
    if #State.messages == 0 then
        return _("Ask anything right from the main Search bar or tap 'Ask…' below.\n\n"
            .. "• Live Colab GPU/AI mode: tap 'Setup' -> 'Export .ipynb', open it at https://colab.research.google.com/ (Run All), and paste the printed tunnel URL.\n"
            .. "• Instant fallback: paste a free Gemini API key in Setup, or tap 'Open Colab' to launch colab.research.google.com with your prompt copied to clipboard.\n"
            .. "• Append-only log: every turn is saved automatically to Q/colab/chat-log.jsonl.")
    end
    local blocks = {}
    for _i, m in ipairs(State.messages) do
        local label = (m.role == "user") and _("You")
            or ((m.role == "assistant") and _("Colab AI") or _("System"))
        blocks[#blocks + 1] = string.format("[%s]\n%s", label, tostring(m.content or ""))
    end
    if State.busy then
        blocks[#blocks + 1] = _("[Colab AI]\nThinking…")
    end
    return table.concat(blocks, "\n\n────────────────────────\n\n")
end

--- One request to the configured LLM, for other apps (e.g. Chat to app).
-- Returns false when no LLM endpoint or key is set up on this device.
function Plugin:complete(messages, on_reply, on_error)
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if ok_sv and not Services.enabled("llm") then
        if on_error then on_error(_("The LLM is switched off in Quick settings.")) end
        return true
    end
    local cfg = config()
    local req = ColabAI.buildRequest{
        endpoint = cfg.endpoint, token = cfg.token, model = cfg.model, api_key = cfg.api_key,
        messages = messages,
    }
    if not req then return false end
    UIManager:nextTick(function()
        local reply, err = sendHttpRequest(req)
        if reply then
            appendLog("assistant", reply, req.mode, cfg.model)
            if on_reply then on_reply(reply) end
        elseif on_error then
            on_error(tostring(err))
        end
    end)
    return true
end

function Plugin:sendPrompt(prompt)
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if ok_sv and not Services.enabled("llm") then
        UIManager:show(InfoMessage:new{ text = _("The LLM is switched off in Quick settings.") })
        return
    end
    prompt = tostring(prompt or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if prompt == "" then return end

    local cfg = config()
    local mode = ColabAI.detectMode(cfg.endpoint, cfg.api_key)
    State.messages[#State.messages + 1] = { role = "user", content = prompt }
    appendLog("user", prompt, mode, cfg.model)

    if mode == "colab_web" then
        if Device:hasClipboard() then pcall(Device.input.setClipboardText, prompt) end
        State.messages[#State.messages + 1] = {
            role = "system",
            content = _("Prompt copied to clipboard. No Colab tunnel URL or Gemini key is set yet.\n"
                .. "Tap 'Open Colab' to launch https://colab.research.google.com/ right now, or tap 'Setup' to paste your Colab URL / export the .ipynb server notebook."),
        }
        if State.win then State.win:refresh() end
        return
    end

    local req, rerr = ColabAI.buildRequest{
        endpoint = cfg.endpoint,
        token = cfg.token,
        model = cfg.model,
        api_key = cfg.api_key,
        messages = State.messages,
    }
    if not req then
        State.messages[#State.messages + 1] = { role = "system", content = tostring(rerr) }
        if State.win then State.win:refresh() end
        return
    end

    State.busy = true
    if State.win then State.win:refresh() end
    UIManager:nextTick(function()
        local reply, err = sendHttpRequest(req)
        State.busy = false
        if reply then
            State.messages[#State.messages + 1] = { role = "assistant", content = reply }
            appendLog("assistant", reply, mode, cfg.model)
        else
            State.messages[#State.messages + 1] = {
                role = "system",
                content = T(_("Colab request failed: %1\n(If your Colab runtime went to sleep, tap 'Open Colab' to wake it.)"), tostring(err)),
            }
        end
        if State.win then State.win:refresh() end
    end)
end

function Plugin:openChat(initial_prompt)
    local function openAskDialog()
        local dlg
        dlg = InputDialog:new{
            title = _("Ask Colab AI"),
            input_hint = _("Type your prompt…"),
            buttons = {{
                { text = _("Cancel"), callback = function() UIManager:close(dlg) end },
                {
                    text = _("Send"),
                    is_enter_default = true,
                    callback = function()
                        local text = dlg:getInputText()
                        UIManager:close(dlg)
                        self:sendPrompt(text)
                    end,
                },
            }},
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end

    local function showMicroAppsMenu()
        local running = State.http_server ~= nil
        local url = "http://127.0.0.1:" .. tostring(State.http_port) .. "/"
        local dlg
        dlg = ButtonDialog:new{
            title = running and T(_("Micro-App Server ON (%1)"), url) or _("Micro-App Server OFF"),
            buttons = {
                {{
                    text = running and _("Stop 127.0.0.1 HTTP server") or _("Start 127.0.0.1 HTTP server"),
                    callback = function()
                        UIManager:close(dlg)
                        if running then
                            self:stopMicroAppServer()
                        else
                            local ok, err = self:startMicroAppServer()
                            if not ok then
                                UIManager:show(InfoMessage:new{ text = T(_("Failed to start server: %1"), tostring(err)), timeout = 3 })
                            end
                        end
                        if State.win then State.win:refresh() end
                    end,
                }},
                {{
                    text = _("Open micro-apps in browser"),
                    enabled = running,
                    callback = function()
                        UIManager:close(dlg)
                        pcall(Device.openLink, Device, url)
                    end,
                }},
                {{
                    text = _("Export Colab server .ipynb to Q/colab/"),
                    callback = function()
                        UIManager:close(dlg)
                        local path, err = exportNotebook()
                        UIManager:show(InfoMessage:new{
                            text = path and T(_("Exported:\n%1"), path) or T(_("Export failed: %1"), tostring(err)),
                            timeout = 4,
                        })
                    end,
                }},
            },
        }
        UIManager:show(dlg)
    end

    local function lastUserPrompt()
        for i = #State.messages, 1, -1 do
            if State.messages[i].role == "user" then return State.messages[i].content end
        end
        return nil
    end

    local function copyLastReply()
        if not Device:hasClipboard() then return end
        local text = formatTranscript()
        for i = #State.messages, 1, -1 do
            if State.messages[i].role == "assistant" then text = State.messages[i].content; break end
        end
        pcall(Device.input.setClipboardText, text)
        UIManager:show(InfoMessage:new{ text = _("Copied to clipboard."), timeout = 1.5 })
    end

    if #State.messages == 0 then
        local synced = loadSharedMemory()
        if #synced > 0 then
            State.messages = synced
        end
    end

    if State.win then
        pcall(UIManager.close, UIManager, State.win)
        State.win = nil
    end

    State.win = AppWindow:open{
        title = _("Colab AI"),
        subtitle = ColabAI.COLAB_URL,
        on_close = function() State.win = nil end,
        build = function(w_self, width, height)
            local cfg = config()
            local mode = ColabAI.detectMode(cfg.endpoint, cfg.api_key)
            local local_models = listLocalModels()
            local gemma_tag = (#local_models > 0) and (#local_models .. " local .gguf") or "no local .gguf yet"
            local mode_text = (mode == "colab_web")
                and T(_("Mode: Launch colab.research.google.com · Q/ai/models: %1 · Shared RAM: Q/ai/memory.jsonl"), gemma_tag)
                or T(_("Mode: %1 · Model: %2 · %3 · Micro-apps: %4"), mode, cfg.model, gemma_tag, State.http_server and ("ON :" .. State.http_port) or "OFF")

            local pad = Size.padding.default
            local inner_w = math.max(80, width - 2 * pad)

            local status_box = TextBoxWidget:new{
                text = mode_text,
                face = Font:getFace("x_smallinfofont"),
                width = inner_w,
            }

            local buttons = ButtonTable:new{
                width = inner_w,
                shrink_unneeded_width = false,
                buttons = {
                    {
                        { text = _("Ask…"), enabled = not State.busy, callback = openAskDialog },
                        { text = _("Open Colab"), callback = function() self:openColabBrowser(lastUserPrompt()) end },
                        { text = _("Setup"), callback = function() self:showSetup(function() if State.win then State.win:refresh() end end) end },
                    },
                    {
                        { text = State.http_server and _("Apps: ON") or _("Micro-Apps"), callback = showMicroAppsMenu },
                        { text = _("Copy"), enabled = Device:hasClipboard(), callback = copyLastReply },
                        {
                            text = _("New"),
                            callback = function()
                                State.session_id = "colab-" .. os.date("%Y%m%d-%H%M%S")
                                State.messages = {}
                                State.busy = false
                                if State.win then State.win:refresh() end
                            end,
                        },
                    },
                },
            }

            local used_h = status_box:getSize().h + buttons:getSize().h + 3 * pad
            local scroll_h = math.max(80, height - used_h)

            local scroller = ScrollTextWidget:new{
                text = formatTranscript(),
                face = Font:getFace("infont", 15),
                width = inner_w,
                height = scroll_h,
                dialog = w_self,
            }

            return VerticalGroup:new{
                align = "center",
                VerticalSpan:new{ width = pad },
                status_box,
                VerticalSpan:new{ width = math.floor(pad / 2) },
                buttons,
                VerticalSpan:new{ width = math.floor(pad / 2) },
                scroller,
            }
        end,
    }

    if initial_prompt and initial_prompt ~= "" then
        self:sendPrompt(initial_prompt)
    end
end

return Plugin
