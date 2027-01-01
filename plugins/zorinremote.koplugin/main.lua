-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Zorin Touch Transfer Remote App (`plugins/zorinremote.koplugin`).

Displays the live computer screen inside Android UniOS and transfers taps, long-press
right-clicks, pan/swipe drags, scroll, and typed text directly to `tools/corridor/zorin_host.py`.
Uses `TouchCache` for immediate t=0 optimistic touch feedback and sleeps at 0 Hz when Live
stream is paused.
]]

local AppWindow = require("apps/kos/appwindow")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Dispatcher = require("dispatcher")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TouchCache = require("apps/kos/touchcache")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ZorinRemote = require("apps/kos/zorinremote")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local T = require("ffi/util").template

local Plugin = WidgetContainer:extend{
    name = "zorinremote",
    is_doc_only = false,
}

local State = {
    host = "",
    token = "",
    remote_w = 1920,
    remote_h = 1080,
    live = false,
    live_cb = nil,
    frame_path = nil,
    last_status = _("Idle (0 Hz) — tap Setup or connect Q/zorin/host.json"),
    last_touch_uv = nil,
    win = nil,
}

local function qRoot() return require("apps/kos/qfractal").here() end

local function loadHostConfig()
    if State.host ~= "" then return end
    local saved = G_reader_settings and G_reader_settings:readSetting("zorin_remote_host")
    local saved_tok = G_reader_settings and G_reader_settings:readSetting("zorin_remote_token")
    if type(saved) == "string" and saved ~= "" then
        State.host = saved
        State.token = saved_tok or ""
        return
    end
    local f = io.open(qRoot() .. "/" .. ZorinRemote.HOST_DESC_REL, "rb")
    if f then
        local raw = f:read("*a")
        f:close()
        local desc = ZorinRemote.parseHostDescriptor(raw)
        if desc and desc.url then
            State.host = desc.url
            State.token = desc.token or ""
            State.remote_w = desc.screen_w or 1920
            State.remote_h = desc.screen_h or 1080
        end
    end
end

local function fetchDesktopFrame(max_w)
    local url, err = ZorinRemote.buildFrameUrl(State.host, max_w or 960)
    if not url then
        State.last_status = T(_("Host not configured (%1)."), tostring(err))
        return false
    end
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socketutil = require("socketutil")
    local chunks = {}
    socketutil:set_timeout(1.5, 3.0)
    local _code, status = http.request{
        url = url,
        method = "GET",
        sink = ltn12.sink.table(chunks),
    }
    socketutil:reset_timeout()
    local png = table.concat(chunks)
    if tostring(status):match("^200") and #png > 64 then
        local dir = qRoot() .. "/.q"
        lfs.mkdir(dir)
        local p = dir .. "/zorin_live_frame.png"
        local f = io.open(p, "wb")
        if f then
            f:write(png)
            f:close()
            State.frame_path = p
            State.last_status = string.format("Connected: %s (%d KB frame)", State.host, math.floor(#png / 1024))
            return true
        end
    end
    State.last_status = T(_("Unreachable: %1 (run python3 tools/corridor/zorin_host.py on PC)"), State.host)
    return false
end

local function sendRemoteEvent(ev)
    -- Immediate t=0 optimistic touch cache commitment before network roundtrip
    if ev.u and ev.v then
        State.last_touch_uv = { u = ev.u, v = ev.v, kind = ev.kind }
        TouchCache.global:primeZone("zorin_viewport", State.last_touch_uv)
        TouchCache.global:commitTouch("zorin_viewport")
    end
    local req, err = ZorinRemote.buildInputRequest(State.host, ev, State.token)
    if not req then
        State.last_status = tostring(err)
        if State.win then State.win:refresh() end
        return
    end
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socketutil = require("socketutil")
    local resp = {}
    socketutil:set_timeout(1.0, 2.0)
    http.request{
        url = req.url,
        method = req.method,
        headers = req.headers,
        source = ltn12.source.string(req.body),
        sink = ltn12.sink.table(resp),
    }
    socketutil:reset_timeout()
    fetchDesktopFrame(960)
    TouchCache.global:reconcile("zorin_viewport", { synced = true, ev = ev.kind })
    if State.win then State.win:refresh() end
end

local function stopLive()
    if State.live_cb then
        UIManager:unschedule(State.live_cb)
        require("apps/kos/ui/seen").forget(State.live_cb)
        State.live_cb = nil
    end
    State.live = false
end

local function startLive()
    stopLive()
    State.live = true
    State.live_cb = function()
        if not State.live or not State.win then
            stopLive()
            return
        end
        local Seen = require("apps/kos/ui/seen") -- the other screen is fetched only while somebody looks at it
        if not Seen.now(State.win) then return Seen.wait(State.win, State.live_cb) end
        if fetchDesktopFrame(960) and State.win then
            State.win:refresh()
        end
        UIManager:scheduleIn(0.6, State.live_cb)
    end
    UIManager:scheduleIn(0.1, State.live_cb)
end

---------------------------------------------------------------- touch surface widget

local RemoteViewport = InputContainer:extend{
    vp_w = 400,
    vp_h = 260,
    frame_path = nil,
}

function RemoteViewport:init()
    self.dimen = Geom:new{ w = self.vp_w, h = self.vp_h }
    local child
    if self.frame_path and lfs.attributes(self.frame_path, "mode") == "file" then
        child = ImageWidget:new{
            file = self.frame_path,
            width = self.vp_w - 4,
            height = self.vp_h - 4,
            scale_factor = 0,
        }
    else
        child = TextBoxWidget:new{
            text = _("Zorin / PC Screen Viewport\n\n1. On your Zorin / Linux / Windows PC run:\n   python3 tools/corridor/zorin_host.py\n2. Tap Setup to enter PC LAN IP (or sync Q/zorin/host.json).\n3. Tap, hold (right-click), or swipe/drag anywhere in this box to control the PC."),
            face = Font:getFace("x_smallinfofont"),
            width = self.vp_w - 6,
        }
    end
    self[1] = FrameContainer:new{
        width = self.vp_w,
        height = self.vp_h,
        bordersize = 1,
        color = Blitbuffer.COLOR_GRAY_9,
        padding = 2,
        CenterContainer:new{
            dimen = Geom:new{ w = self.vp_w - 4, h = self.vp_h - 4 },
            child,
        },
    }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
end

function RemoteViewport:onTap(_arg, ges)
    local d = self[1].dimen or self.dimen
    local u, v = ZorinRemote.touchToNormalized(
        ges.pos.x, ges.pos.y, d.x, d.y, d.w, d.h, State.remote_w, State.remote_h
    )
    sendRemoteEvent({ kind = "tap", u = u, v = v })
    return true
end

function RemoteViewport:onHold(_arg, ges)
    local d = self[1].dimen or self.dimen
    local u, v = ZorinRemote.touchToNormalized(
        ges.pos.x, ges.pos.y, d.x, d.y, d.w, d.h, State.remote_w, State.remote_h
    )
    sendRemoteEvent({ kind = "right_click", u = u, v = v })
    return true
end

function RemoteViewport:onSwipe(_arg, ges)
    local d = self[1].dimen or self.dimen
    local u1, v1 = ZorinRemote.touchToNormalized(
        ges.pos.x, ges.pos.y, d.x, d.y, d.w, d.h, State.remote_w, State.remote_h
    )
    local dx = (ges.direction == "east" and 0.12) or (ges.direction == "west" and -0.12) or 0
    local dy = (ges.direction == "south" and 0.12) or (ges.direction == "north" and -0.12) or 0
    sendRemoteEvent({
        kind = "drag",
        u = u1, v = v1,
        u2 = math.max(0, math.min(1, u1 + dx)),
        v2 = math.max(0, math.min(1, v1 + dy)),
    })
    return true
end

---------------------------------------------------------------- dialogs & window

function Plugin:openSetupDialog()
    local dlg
    dlg = MultiInputDialog:new{
        title = _("Zorin / Desktop Host Setup"),
        fields = {
            {
                text = State.host,
                hint = _("PC LAN IP or URL (e.g. 192.168.1.40:8794)"),
            },
            {
                text = State.token,
                hint = _("Optional X-Zorin-Token"),
            },
        },
        buttons = {{
            {
                text = _("Cancel"),
                id = "close",
                callback = function() UIManager:close(dlg) end,
            },
            {
                text = _("Connect"),
                is_enter_default = true,
                callback = function()
                    local fields = dlg:getFields()
                    UIManager:close(dlg)
                    local norm = ZorinRemote.normalizeHost(fields[1] or "")
                    State.host = norm or (fields[1] or "")
                    State.token = fields[2] or ""
                    if G_reader_settings then
                        G_reader_settings:saveSetting("zorin_remote_host", State.host)
                        G_reader_settings:saveSetting("zorin_remote_token", State.token)
                    end
                    fetchDesktopFrame(960)
                    if State.win then State.win:refresh() end
                end,
            },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function Plugin:openTypeDialog()
    local dlg
    dlg = InputDialog:new{
        title = _("Type text / key to Zorin PC"),
        input = "",
        input_hint = _("Text to type on your PC…"),
        buttons = {{
            {
                text = _("Cancel"),
                id = "close",
                callback = function() UIManager:close(dlg) end,
            },
            {
                text = _("Enter key"),
                callback = function()
                    UIManager:close(dlg)
                    sendRemoteEvent({ kind = "key", key = "Return" })
                end,
            },
            {
                text = _("Send text"),
                is_enter_default = true,
                callback = function()
                    local txt = dlg:getInputText() or ""
                    UIManager:close(dlg)
                    if txt ~= "" then
                        sendRemoteEvent({ kind = "text", text = txt })
                    end
                end,
            },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function Plugin:onDispatcherRegisterActions()
    Dispatcher:registerAction("show_zorin_remote", {
        category = "none",
        event = "ShowZorinRemote",
        title = _("Zorin Touch Remote"),
        general = true,
    })
end

function Plugin:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function Plugin:addToMainMenu(menu_items)
    menu_items.kos_zorin_remote = {
        text = _("Zorin Desktop Touch Remote"),
        sorting_hint = "tools",
        callback = function() self:launchApp() end,
    }
end

function Plugin:onShowZorinRemote()
    self:launchApp()
    return true
end

function Plugin:launchApp()
    loadHostConfig()
    if State.win then
        stopLive()
        pcall(UIManager.close, UIManager, State.win)
        State.win = nil
    end

    State.win = AppWindow:open{
        title = _("Zorin Touch Remote"),
        subtitle = _("Android ↔ Zorin / Desktop Screen & Touch Transfer"),
        on_close = function()
            stopLive()
            State.win = nil
        end,
        build = function(_w_self, width, height)
            local pad = 0 -- the window has a margin
            local inner_w = math.max(160, width - 2 * pad)
            local uv_str = State.last_touch_uv
                and string.format(" · last touch (%.2f, %.2f) [%s]", State.last_touch_uv.u, State.last_touch_uv.v, State.last_touch_uv.kind)
                or ""

            local status_box = TextBoxWidget:new{
                text = tostring(State.last_status) .. uv_str,
                face = Font:getFace("xx_smallinfofont"),
                width = inner_w,
            }

            local controls = ButtonTable:new{
                width = inner_w,
                shrink_unneeded_width = false,
                buttons = {
                    {
                        {
                            text = _("⟳ Frame"),
                            callback = function()
                                fetchDesktopFrame(960)
                                if State.win then State.win:refresh() end
                            end,
                        },
                        {
                            text = State.live and _("⏸ Pause (0Hz)") or _("▶ Live View"),
                            callback = function()
                                if State.live then
                                    stopLive()
                                    State.last_status = _("Paused (0 Hz idle).")
                                    if State.win then State.win:refresh() end
                                else
                                    startLive()
                                end
                            end,
                        },
                        {
                            text = _("⌨ Type"),
                            callback = function() self:openTypeDialog() end,
                        },
                        {
                            text = _("Setup"),
                            callback = function() self:openSetupDialog() end,
                        },
                    },
                    {
                        {
                            text = _("Scroll ↑"),
                            callback = function() sendRemoteEvent({ kind = "scroll", dy = 120 }) end,
                        },
                        {
                            text = _("Scroll ↓"),
                            callback = function() sendRemoteEvent({ kind = "scroll", dy = -120 }) end,
                        },
                        {
                            text = _("Super / Menu"),
                            callback = function() sendRemoteEvent({ kind = "key", key = "Super_L" }) end,
                        },
                        {
                            text = _("Esc"),
                            callback = function() sendRemoteEvent({ kind = "key", key = "Escape" }) end,
                        },
                    },
                },
            }

            local used_h = status_box:getSize().h + controls:getSize().h + pad * 4
            local vp_h = math.max(140, height - used_h)
            local viewport = RemoteViewport:new{
                vp_w = inner_w,
                vp_h = vp_h,
                frame_path = State.frame_path,
            }

            return VerticalGroup:new{
                align = "center",
                VerticalSpan:new{ width = math.floor(pad * 0.5) },
                status_box,
                VerticalSpan:new{ width = math.floor(pad * 0.5) },
                viewport,
                VerticalSpan:new{ width = math.floor(pad * 0.5) },
                controls,
            }
        end,
    }
end

return Plugin
