--[[--
Service Center: unified one-tap control & programming hub for KOReader OS.

Combines:
  * Adaptive Ping-Pong Reply Timeout: measures ping-pong reply turnaround & total
    conversation length, predicts the next expected update timestamp, and sleeps
    at 0 Hz until that window opens before checking signal/messages.
  * Reusable Service Registry (Q/services/registry.json): one-tap Google Colab
    background jobs, Google Services/Actions, Local Gemma / Colab AI workflows,
    and Termux one-liners — synced across all entangled devices via Q.
  * Built-in Code & Script Editor + LLM linking: edit or create reusable services
    and scripts right inside the center (or ask your linked local LLM / Colab AI).
]]

local AppWindow = require("apps/kos/appwindow")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local ColabAI = require("apps/kos/colabai")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local ServiceCenter = require("apps/kos/servicecenter")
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

local PingPong = ServiceCenter.PingPong

local Plugin = WidgetContainer:extend{
    name = "servicecenter",
    is_doc_only = false,
}

local State = {
    services = nil,
    cadence = PingPong.new("active-chat"),
    armed = false,
    timer_cb = nil,
    last_status = _("Ready"),
    win = nil,
}

---------------------------------------------------------------- Q persistence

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
        if lfs.attributes(cur, "mode") ~= "directory" then lfs.mkdir(cur) end
    end
    return lfs.attributes(path, "mode") == "directory"
end

local function registryPath()
    return qRoot() .. "/services/registry.json"
end

local function appendRunLog(service_id, kind, status, detail)
    local dir = qRoot() .. "/services"
    ensureDir(dir)
    local f = io.open(dir .. "/runs.jsonl", "ab")
    if not f then return end
    f:write(ServiceCenter.formatRunLog{
        service_id = service_id,
        kind = kind,
        status = status,
        detail = detail,
    } .. "\n")
    f:close()
end

local function saveRegistry()
    local dir = qRoot() .. "/services"
    ensureDir(dir)
    local f = io.open(registryPath(), "wb")
    if not f then return false end
    f:write(ServiceCenter.encodeRegistry(State.services or ServiceCenter.defaultServices()))
    f:close()
    return true
end

local function loadRegistry()
    if State.services then return State.services end
    local f = io.open(registryPath(), "rb")
    if f then
        local raw = f:read("*a")
        f:close()
        local decoded = ServiceCenter.decodeRegistry(raw)
        if decoded and #decoded > 0 then
            State.services = decoded
            return State.services
        end
    end
    State.services = ServiceCenter.defaultServices()
    saveRegistry()
    return State.services
end

---------------------------------------------------------------- adaptive ping-pong scheduler

local function checkSignalNow()
    -- Sync Overview message store if available on Android (lightweight, on-demand only!)
    local ok_b, Bridge = pcall(require, "plugins/overview.koplugin/overviewBridge")
    if ok_b and Bridge and Bridge.sync then
        pcall(Bridge.sync)
    end
    -- Also trigger async Q check if present
    local pred = PingPong.predictNextCheck(State.cadence, os.time())
    appendRunLog("pingpong-check", "pingpong", "checked",
        string.format("wait=%ds expected=%ds misses=%d", pred.wait_s, pred.expected_reply_s, pred.misses))
    return pred
end

local function disarmPingPong()
    if State.timer_cb then
        UIManager:unschedule(State.timer_cb)
        State.timer_cb = nil
    end
    State.armed = false
end

local function armPingPong()
    disarmPingPong()
    State.armed = true
    local pred = PingPong.predictNextCheck(State.cadence, os.time())
    State.last_status = T(_("Armed: sleeping %1 until predicted reply window."), PingPong.formatDuration(pred.wait_s))
    State.timer_cb = function()
        if not State.armed then return end
        checkSignalNow()
        PingPong.recordMiss(State.cadence)
        local next_p = PingPong.predictNextCheck(State.cadence, os.time())
        State.last_status = T(_("Checked signal; next adaptive check in %1 (miss #%2)."),
            PingPong.formatDuration(next_p.wait_s), next_p.misses)
        UIManager:scheduleIn(next_p.wait_s, State.timer_cb)
        if State.win then State.win:refresh() end
    end
    UIManager:scheduleIn(pred.wait_s, State.timer_cb)
    if State.win then State.win:refresh() end
end

---------------------------------------------------------------- reusable 1-tap runner

local function runColabBackgroundJob(svc)
    local ep = ColabAI.normalizeEndpoint(G_reader_settings and G_reader_settings:readSetting("colab_ai_url"))
    if not ep then
        appendRunLog(svc.id, svc.kind, "needs_colab", "no colab_ai_url set")
        if Device:hasClipboard() and svc.payload ~= "" then
            pcall(Device.input.setClipboardText, svc.payload)
        end
        UIManager:show(InfoMessage:new{
            text = T(_("No Colab URL set yet. Opening %1 so you can run the Colab worker cell, then paste its URL in Colab AI -> Setup."), ColabAI.COLAB_URL),
            timeout = 4,
        })
        pcall(Device.openLink, Device, ColabAI.COLAB_URL)
        return
    end
    local url = ep .. ((svc.target and svc.target ~= "" and svc.target:sub(1, 1) == "/") and svc.target or "/run_job")
    local ltn12 = require("ltn12")
    local socketutil = require("socketutil")
    local transport = (url:sub(1, 8) == "https://") and require("ssl.https") or require("socket.http")
    local body = string.format('{"job":%q,"payload":%q,"source":"koreader-service-center"}', svc.id, svc.payload or "")
    local headers = {
        ["Content-Type"] = "application/json",
        ["Content-Length"] = tostring(#body),
    }
    local token = G_reader_settings and G_reader_settings:readSetting("colab_ai_token") or ""
    if token ~= "" then headers["Authorization"] = "Bearer " .. token end

    local sink = {}
    socketutil:set_timeout(10, 30)
    local ok, code = transport.request{
        url = url, method = "POST", headers = headers,
        source = ltn12.source.string(body),
        sink = ltn12.sink.table(sink),
    }
    socketutil:reset_timeout()
    local raw = table.concat(sink)
    if ok and tonumber(code) and tonumber(code) >= 200 and tonumber(code) < 300 then
        local reply = ColabAI.extractReply(raw) or raw:sub(1, 240)
        State.last_status = T(_("%1: OK"), svc.name)
        appendRunLog(svc.id, svc.kind, "ok", tostring(reply):sub(1, 200))
        UIManager:show(InfoMessage:new{ text = T(_("%1\n\n%2"), svc.name, tostring(reply)), timeout = 5 })
    else
        local msg = string.format("HTTP %s: %s", tostring(code), raw:sub(1, 160))
        State.last_status = T(_("%1 failed: %2"), svc.name, msg)
        appendRunLog(svc.id, svc.kind, "error", msg)
        UIManager:show(InfoMessage:new{ text = State.last_status, icon = "notice-warning", timeout = 4 })
    end
    if State.win then State.win:refresh() end
end

local function runTermuxOneliner(svc)
    local script = svc.target or ""
    local args = svc.payload or ""
    if Device:isAndroid() then
        local cmd = string.format(
            "am startservice --user 0 -n com.termux/.app.RunCommandService -a com.termux.RUN_COMMAND "
            .. "--es com.termux.RUN_COMMAND_PATH '/data/data/com.termux/files/usr/bin/bash' "
            .. "--esa com.termux.RUN_COMMAND_ARGUMENTS '%s%s' "
            .. "--ez com.termux.RUN_COMMAND_BACKGROUND true >/dev/null 2>&1 &",
            script, (args ~= "" and ("," .. args) or "")
        )
        os.execute(cmd)
        State.last_status = T(_("Launched one-liner: %1"), svc.name)
        appendRunLog(svc.id, svc.kind, "launched", script .. " " .. args)
        UIManager:show(InfoMessage:new{ text = State.last_status, timeout = 2.5 })
    else
        State.last_status = T(_("One-liner queued: %1 %2"), script, args)
        appendRunLog(svc.id, svc.kind, "queued", script .. " " .. args)
        UIManager:show(InfoMessage:new{ text = State.last_status, timeout = 2.5 })
    end
    if State.win then State.win:refresh() end
end

function Plugin:executeService(svc)
    if not svc then return end
    if svc.kind == "google_action" then
        State.last_status = T(_("Opened: %1"), svc.name)
        appendRunLog(svc.id, svc.kind, "opened", svc.target)
        pcall(Device.openLink, Device, svc.target)
        if State.win then State.win:refresh() end
    elseif svc.kind == "colab_job" then
        runColabBackgroundJob(svc)
    elseif svc.kind == "local_llm" then
        appendRunLog(svc.id, svc.kind, "prompted", svc.payload)
        UIManager:broadcastEvent(Event:new("AskColabAI", svc.payload ~= "" and svc.payload or svc.name))
    elseif svc.kind == "oneliner" then
        runTermuxOneliner(svc)
    elseif svc.kind == "pingpong" then
        armPingPong()
    end
end

---------------------------------------------------------------- service editor / programmer

function Plugin:editServiceDialog(existing)
    local is_new = (existing == nil)
    local s = existing or { id = "", name = "", kind = "colab_job", target = "/run_job", payload = "", description = "" }
    local dlg
    dlg = MultiInputDialog:new{
        title = is_new and _("New reusable service / script") or T(_("Edit: %1"), s.name),
        fields = {
            { text = s.name, hint = _("Service name") },
            { text = s.kind, hint = _("Kind: colab_job | google_action | local_llm | oneliner") },
            { text = s.target, hint = _("Target URL, Colab route (/run_job), or script path") },
            { text = s.payload, hint = _("Payload / prompt / code one-liner / args") },
        },
        buttons = {{
            { text = _("Cancel"), callback = function() UIManager:close(dlg) end },
            {
                text = _("Ask LLM"),
                callback = function()
                    local f = dlg:getFields()
                    UIManager:close(dlg)
                    local prompt = "Write a clean reusable " .. (f[2] ~= "" and f[2] or "colab_job")
                        .. " for KOReader OS Service Center named '" .. (f[1] ~= "" and f[1] or "custom-service")
                        .. "' targeting '" .. (f[3] or "") .. "'. Current draft: " .. (f[4] or "")
                    UIManager:broadcastEvent(Event:new("AskColabAI", prompt))
                end,
            },
            {
                text = _("Save"),
                is_enter_default = true,
                callback = function()
                    local f = dlg:getFields()
                    local list = loadRegistry()
                    local saved, err = ServiceCenter.upsert(list, {
                        id = s.id,
                        name = f[1],
                        kind = f[2] ~= "" and f[2] or "colab_job",
                        target = f[3],
                        payload = f[4],
                        description = s.description,
                    })
                    if not saved then
                        UIManager:show(InfoMessage:new{ text = tostring(err), icon = "notice-warning", timeout = 3 })
                        return
                    end
                    saveRegistry()
                    UIManager:close(dlg)
                    State.last_status = T(_("Saved reusable service: %1"), saved.name)
                    if State.win then State.win:refresh() end
                end,
            },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

---------------------------------------------------------------- plugin hooks & window

function Plugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_service_center", {
        category = "none",
        event = "ShowServiceCenter",
        title = _("Service Center"),
        general = true,
    })
end

function Plugin:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function Plugin:addToMainMenu(menu_items)
    menu_items.kos_service_center = {
        text = _("Service Center (Colab / Actions / Ping-Pong)"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

function Plugin:onShowServiceCenter()
    self:launchApp()
    return true
end

function Plugin:launchApp()
    loadRegistry()
    if State.win then
        pcall(UIManager.close, UIManager, State.win)
        State.win = nil
    end

    State.win = AppWindow:open{
        title = _("Service Center"),
        subtitle = _("Reusable Colab · Google Actions · Local LLM · Ping-Pong"),
        on_close = function() State.win = nil end,
        build = function(w_self, width, _height)
            local pad = Size.padding.default
            local inner_w = math.max(80, width - 2 * pad)
            local pred = PingPong.predictNextCheck(State.cadence, os.time())

            local radar_text = string.format(
                "Ping-Pong Cadence (%d replies · span %s)\n"
                .. "Avg reply: %s · Jitter: ±%s · Next check: %s (%s)\n"
                .. "Status: %s",
                pred.sample_count,
                PingPong.formatDuration(pred.total_span_s),
                PingPong.formatDuration(pred.expected_reply_s),
                PingPong.formatDuration(pred.jitter_s),
                PingPong.formatDuration(pred.wait_s),
                State.armed and _("ARMED") or _("IDLE"),
                tostring(State.last_status)
            )

            local radar_box = TextBoxWidget:new{
                text = radar_text,
                face = Font:getFace("x_smallinfofont"),
                width = inner_w,
            }

            local radar_btns = ButtonTable:new{
                width = inner_w,
                shrink_unneeded_width = false,
                buttons = {{
                    {
                        text = _("Sent msg"),
                        callback = function()
                            PingPong.recordSent(State.cadence, os.time())
                            armPingPong()
                        end,
                    },
                    {
                        text = _("Got reply"),
                        callback = function()
                            local dt = PingPong.recordReply(State.cadence, os.time())
                            disarmPingPong()
                            State.last_status = dt
                                and T(_("Reply recorded (%1). Updated adaptive average."), PingPong.formatDuration(dt))
                                or _("Reply timestamp recorded.")
                            if State.win then State.win:refresh() end
                        end,
                    },
                    {
                        text = State.armed and _("Disarm") or _("Arm check"),
                        callback = function()
                            if State.armed then
                                disarmPingPong()
                                State.last_status = _("Adaptive check disarmed (0 Hz idle).")
                                if State.win then State.win:refresh() end
                            else
                                armPingPong()
                            end
                        end,
                    },
                }},
            }

            local svc_rows = {}
            local services = loadRegistry()
            for _i, svc in ipairs(services) do
                svc_rows[#svc_rows + 1] = {
                    {
                        text = "▶ " .. svc.name,
                        callback = function() self:executeService(svc) end,
                        hold_callback = function() self:editServiceDialog(svc) end,
                    },
                    {
                        text = _("Code"),
                        callback = function() self:editServiceDialog(svc) end,
                    },
                }
            end
            svc_rows[#svc_rows + 1] = {
                { text = _("+ New Service / Script"), callback = function() self:editServiceDialog(nil) end },
                {
                    text = _("Sync to Q"),
                    callback = function()
                        saveRegistry()
                        UIManager:show(InfoMessage:new{
                            text = T(_("Saved %1 reusable services to:\n%2"), #services, registryPath()),
                            timeout = 2.5,
                        })
                    end,
                },
            }

            local svc_table = ButtonTable:new{
                width = inner_w,
                shrink_unneeded_width = false,
                buttons = svc_rows,
                show_parent = w_self,
            }

            return VerticalGroup:new{
                align = "center",
                VerticalSpan:new{ width = pad },
                radar_box,
                VerticalSpan:new{ width = math.floor(pad / 2) },
                radar_btns,
                VerticalSpan:new{ width = pad },
                svc_table,
            }
        end,
    }
end

return Plugin
