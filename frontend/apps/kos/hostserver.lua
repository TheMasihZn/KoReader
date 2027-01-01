-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Carries UniOS's windows to a viewer on another system (functions/hostWindows.function). It listens on this device only
(127.0.0.1): others reach it through a tunnel that knows who they are (SSH, adb, or Q's own between paired devices).

    HostServer.start()  -> true, or nil and why          HostServer.stop()
    HostServer.key()    what a viewer has to say first; a new one at every start
    HostServer.address() -> "http://127.0.0.1:7304/#key=…"
    HostServer.viewers() -> how many are looking

HTTP gives the viewer itself (plugins/hostwindows.koplugin/web). All else is one WebSocket, /windows?key=…&mode=windows|monitor.
From the viewer, JSON, `id` = the window:
    { t = "launch", app, w, h }  { t = "size", id, w, h }  { t = "close", id }  { t = "ack", id }
    { t = "down"|"move"|"up", id, x, y }  { t = "wheel", id, x, y, steps }  { t = "text", id, text }  { t = "key", id, key, held = {} }
To the viewer, JSON { t = "apps", apps, name, density = pixels here for one there } { t = "window", id, app, title, w, h, main } { t = "gone", id } { t = "copied", text }
{ t = "refused", app, why }, and pictures as bytes, numbers little endian:
    1 (u8)  id (u32)  x y w h (u16 each)  then w*h pixels RGBA, packed as one Zstandard frame
A window's next picture waits until the last one was acknowledged, so a slow line gets fewer pictures and not later ones.
]]

local bit = require("bit")
local ffi = require("ffi")
local JSON = require("json")
local logger = require("logger")
local socket = require("socket")

local function WakeFd() return require("device/android/wakefd") end
local HostServer = { PORT = 7304, LONGEST = 1024 * 1024, TRIES = 5, WAIT = 30 }

local listener, key, clients
local refused, until_when = 0, 0

------------------------------------------------------------------------ pure

--- What the server answers to a WebSocket's key (RFC 6455).
function HostServer.accept(asked)
    local sha2 = require("ffi/sha2")
    local digest = sha2.sha1(asked .. "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"):gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end)
    return (require("mime").b64(digest))
end

--- One frame to a viewer. kind: 1 text, 2 bytes, 8 end, 10 answer to a ping.
function HostServer.pack(kind, data)
    local n = #data
    local head = string.char(128 + kind)
    if n < 126 then return head .. string.char(n) .. data end
    if n < 65536 then return head .. string.char(126, bit.rshift(n, 8), bit.band(n, 255)) .. data end
    return head .. string.char(127, 0, 0, 0, 0, bit.band(bit.rshift(n, 24), 255), bit.band(bit.rshift(n, 16), 255),
        bit.band(bit.rshift(n, 8), 255), bit.band(n, 255)) .. data
end

--- One frame from a viewer: kind, data, last, the rest. nil: not whole yet. false: not a frame we take.
function HostServer.unpack(buffer)
    if #buffer < 6 then return nil end
    local a, b = buffer:byte(1, 2)
    local n, from = bit.band(b, 127), 3
    if b < 128 or bit.band(a, 0x70) ~= 0 then return false end -- viewers must mask
    if n == 126 then
        if #buffer < 8 then return nil end
        local h, l = buffer:byte(3, 4)
        n, from = h * 256 + l, 5
    elseif n == 127 then
        if #buffer < 14 then return nil end
        n = 0
        for i = 3, 10 do n = n * 256 + buffer:byte(i) end
        from = 11
    end
    if n > HostServer.LONGEST then return false end
    if #buffer < from + 3 + n then return nil end
    local mask = { buffer:byte(from, from + 3) }
    local out = ffi.new("uint8_t[?]", n + 1)
    ffi.copy(out, buffer:sub(from + 4, from + 3 + n), n)
    for i = 0, n - 1 do out[i] = bit.bxor(out[i], mask[i % 4 + 1]) end
    return bit.band(a, 15), ffi.string(out, n), a >= 128, buffer:sub(from + 4 + n)
end

local function u16(n) return string.char(bit.band(n, 255), bit.rshift(n, 8)) end
function HostServer.picture(id, x, y, w, h, bytes)
    return "\1" .. u16(bit.band(id, 65535)) .. u16(bit.rshift(id, 16)) .. u16(x) .. u16(y) .. u16(w) .. u16(h) .. bytes
end

--- Is this what the key says? Capitals, blanks and dashes don't matter, for who types it.
function HostServer.same(a, b)
    local function plain(s) return (tostring(s or ""):lower():gsub("[^%w]", "")) end
    a, b = plain(a), plain(b)
    if #a ~= #b or a == "" then return false end
    local d = 0
    for i = 1, #a do d = bit.bor(d, bit.bxor(a:byte(i), b:byte(i))) end
    return d == 0
end

------------------------------------------------------------------------ on the device

local function HostScreen() return require("apps/kos/hostscreen") end

local LETTERS = "abcdefghjkmnpqrstuvwxyz234567899" -- 32, without the ones that look alike
local function newKey()
    local f = assert(io.open("/dev/urandom", "rb"))
    local s = f:read(16)
    f:close()
    return (s:gsub(".", function(c) local i = c:byte() % 32 + 1 return LETTERS:sub(i, i) end):gsub("(....)", "%1-", 3))
end

local WEB = "plugins/hostwindows.koplugin/web/"
local TYPES = { html = "text/html; charset=utf-8", js = "text/javascript; charset=utf-8", jar = "application/java-archive", png = "image/png",
    webmanifest = "application/manifest+json" }

local icons = {}
--- A program's icon as a PNG, 64 x 64: the same one UniOS shows.
local function icon(id)
    if icons[id] then return icons[id] end
    local app = require("apps/kos/appregistry").app(id)
    if not app then return end
    local ok, png = pcall(function()
        local BB = require("ffi/blitbuffer")
        local args = { width = 48, height = 48, alpha = true }
        for k, v in pairs(app.icon_args or { file = require("apps/kos/appicons").app(app) }) do args[k] = v end
        local widget = require("ui/widget/iconwidget"):new(args)
        local bb = BB.new(64, 64, BB.TYPE_BBRGB32)
        bb:fill(BB.COLOR_WHITE)
        widget:paintTo(bb, 8, 8)
        widget:free()
        local path = require("datastorage"):getDataDir() .. "/cache/hostserver-icon.png" -- os.tmpname finds no place on Android
        require("util").makePath(path:match("^(.*)/"))
        require("ffi/png").encodeToFile(path, ffi.cast("uint8_t*", bb.data), 64, 64, 4)
        bb:free()
        local f = assert(io.open(path, "rb"))
        local s = f:read("*a")
        f:close()
        os.remove(path)
        return s
    end)
    if not ok then logger.warn("HostServer: icon of", id, png) return end
    icons[id] = png
    return png
end

local function reply(c, status, kind, body)
    c.out = ("HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nConnection: close\r\n\r\n%s")
        :format(status, kind or "text/plain", #body, body)
    c.ending = true
end

local function tell(c, message) c.out = c.out .. HostServer.pack(1, JSON.encode(message)) end

local function apps()
    local out = {}
    for _, app in ipairs(require("apps/kos/appregistry"):getApps()) do
        if HostScreen().can(app) then out[#out + 1] = { id = app.id, title = app.title } end
    end
    return out
end

local function viewer()
    for _, c in ipairs(clients or {}) do if c.viewer then return c end end
end

local function begin(c, query)
    if os.time() < until_when then return reply(c, "429 Too Many Requests", nil, "Too many wrong keys. Wait half a minute.") end
    if not HostServer.same(query.key, key) then
        refused = refused + 1
        if refused >= HostServer.TRIES then refused, until_when = 0, os.time() + HostServer.WAIT end
        return reply(c, "403 Forbidden", nil, "The key is not right.")
    end
    refused = 0
    local before = viewer()
    if before then before.ending = true before.viewer = nil end -- one looks at a time: the newest
    c.out = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " .. HostServer.accept(c.asked) .. "\r\n\r\n"
    c.viewer, c.seen, c.asked_for, c.monitor = true, {}, {}, query.mode == "monitor"
    require("ui/uimanager").ZMQ_TIMEOUT = 12 * 1000
    tell(c, { t = "apps", apps = apps(), name = require("device").model, density = require("device").screen:getDPI() / 160 })
    local Host = HostScreen()
    if query.mode == "monitor" then Host.monitor() else
        for _, s in pairs(Host.all()) do if s.main then s:close() end end
    end
    for _, s in pairs(Host.all()) do
        s.told, s.waiting = nil, nil
        s:_free() -- the whole picture again
        s:damaged(0, 0, s.w, s.h)
    end
end

local function request(c)
    local head, rest = c.inp:match("^(.-)\r\n\r\n(.*)$")
    if not head then
        if #c.inp > 16384 then c.ending = true end
        return
    end
    c.inp = rest
    local method, path, query = head:match("^(%u+) ([^%s?]*)%??(%S*) HTTP")
    local headers = {}
    for name, value in head:gmatch("\r\n([^:\r\n]+):%s*([^\r\n]*)") do headers[name:lower()] = value end
    if method ~= "GET" then return reply(c, "405 Method Not Allowed", nil, "") end
    local q = {}
    for k, v in query:gmatch("([%w_]+)=([^&]*)") do q[k] = v:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end) end
    if path == "/windows" and headers["sec-websocket-key"] then
        local origin = headers.origin
        if origin and origin:gsub("^https?://", "") ~= headers.host then return reply(c, "403 Forbidden", nil, "") end -- another site's page
        c.asked = headers["sec-websocket-key"]
        return begin(c, q)
    end
    local id = path:match("^/icon/([%w_]+)%.png$")
    if id then
        local png = HostServer.same(q.key, key) and icon(id)
        return reply(c, png and "200 OK" or "404 Not Found", png and TYPES.png, png or "")
    end
    local name = path == "/" and "index.html" or path:match("^/([%w_%-]+%.%l+)$")
    local f = name and io.open(WEB .. name, "rb")
    if not f then return reply(c, "404 Not Found", nil, "") end
    local body = f:read("*a")
    f:close()
    reply(c, "200 OK", TYPES[name:match("%.(%l+)$")] or "application/octet-stream", body)
end

local function find(id)
    for _, app in ipairs(require("apps/kos/appregistry"):getApps()) do if app.id == id then return app end end
end

local function message(c, m)
    local s = m.id and HostScreen().all()[m.id]
    if m.t == "launch" then
        local app = find(m.app)
        local screen, why
        if app then screen, why = HostScreen().launch(app, { w = m.w or 900, h = m.h or 700 }) end
        if not screen or why then tell(c, { t = "refused", app = m.app, why = why or "missing" }) else c.asked_for[screen.id] = m.app end
    elseif not s then
        return
    elseif m.t == "ack" then s.waiting = nil
    elseif m.t == "size" then s:resize(m.w, m.h)
    elseif m.t == "close" then s:close()
    elseif m.t == "text" then s:text(tostring(m.text or ""))
    elseif m.t == "key" then s:key(tostring(m.key), type(m.held) == "table" and m.held or nil)
    elseif m.t == "down" or m.t == "move" or m.t == "up" or m.t == "wheel" then s:pointer(m.t, tonumber(m.x) or 0, tonumber(m.y) or 0, tonumber(m.steps) or 1)
    end
end

local function frames(c)
    while c.viewer do
        local kind, data, last, rest = HostServer.unpack(c.inp)
        if kind == nil then return end
        if kind == false or not last and kind ~= 0 and #data > HostServer.LONGEST then c.ending = true return end
        c.inp = rest
        if kind == 8 then c.ending = true return
        elseif kind == 9 then c.out = c.out .. HostServer.pack(10, data)
        elseif kind <= 2 then
            c.part = (kind == 0 and c.part or "") .. data
            if #c.part > HostServer.LONGEST then c.ending = true return end
            if last then
                local ok, m = pcall(JSON.decode, c.part)
                c.part = nil
                if ok and type(m) == "table" then
                    -- a fault of a program must not end the line to all the others
                    local fine, err = pcall(message, c, m)
                    if not fine then logger.err("HostServer:", m.t, "failed:", err) end
                end
            end
        end
    end
end

local function send(c)
    if c.out == "" then return end
    local _, err, sent = c.socket:send(c.out, 1)
    if not err then c.out = "" elseif err == "timeout" then c.out = c.out:sub((sent or 0) + 1) else c.gone = true end
end

local function pictures()
    local c = viewer()
    if not c then return end
    local all = HostScreen().all()
    for id in pairs(c.seen) do
        if not all[id] then
            c.seen[id] = nil
            tell(c, { t = "gone", id = id })
        end
    end
    for id, app in pairs(c.asked_for) do
        if c.seen[id] then c.asked_for[id] = nil
        elseif not all[id] then
            c.asked_for[id] = nil
            tell(c, { t = "refused", app = app, why = "it showed no window; it may have switched something on or off on the device" })
        end
    end
    for id, s in pairs(all) do
        if (s.main or not c.monitor) and not s.waiting and #c.out < 4 * 1024 * 1024 then
            local x, y, w, h, bytes = s:frame()
            if not s.told or s.told_w ~= s.w or s.told_h ~= s.h then
                s.told, s.told_w, s.told_h, c.seen[id] = true, s.w, s.h, true
                tell(c, { t = "window", id = id, app = s.app, title = s.title, w = s.w, h = s.h, main = s.main })
            end
            if x then
                c.out = c.out .. HostServer.pack(2, HostServer.picture(id, x, y, w, h, bytes))
                s.waiting = true
            end
        end
    end
    send(c)
end

-- UIManager asks this in every round of its loop. On Android the sockets themselves wake it; elsewhere, or while something is still to be sent or
-- a newcomer may have to be sent away, it looks again after a moment.
local poll = {}
local awaited = {} -- socket -> it wakes us
function poll:wakes()
    if not listener or not awaited[listener] then return false end
    for _, c in ipairs(clients) do if c.out ~= "" or not c.viewer or not awaited[c.socket] then return false end end
    return true
end
function poll:waitEvent()
    if not listener then return end
    local new = listener:accept()
    if new then
        new:settimeout(0)
        new:setoption("tcp-nodelay", true)
        awaited[new] = WakeFd().add(new)
        clients[#clients + 1] = { socket = new, inp = "", out = "", since = os.time() }
    end
    for i = #clients, 1, -1 do
        local c = clients[i]
        for _ = 1, 32 do
            local data, err, part = c.socket:receive(65536)
            data = data or part
            if data and data ~= "" then c.inp = c.inp .. data end
            if err == "closed" then c.gone = true end
            if err then break end
        end
        if not c.ending then
            if c.viewer then frames(c) else request(c) if c.viewer then frames(c) end end
        end
        send(c)
        if c.gone or c.ending and c.out == "" or not c.viewer and os.time() - c.since > 30 then
            WakeFd().remove(c.socket)
            awaited[c.socket] = nil
            c.socket:close()
            table.remove(clients, i)
            if not viewer() then require("ui/uimanager").ZMQ_TIMEOUT = 50 * 1000 end
        end
    end
end

function HostServer.running() return listener ~= nil end
function HostServer.key() return key end
function HostServer.address() return ("http://127.0.0.1:%d/#key=%s"):format(HostServer.PORT, key or "") end
function HostServer.viewers() return viewer() and 1 or 0 end

function HostServer.start()
    if listener then return true end
    local made, why = socket.bind("127.0.0.1", HostServer.PORT)
    if not made then return nil, why end
    made:settimeout(0)
    listener, clients, key = made, {}, newKey()
    awaited[made] = WakeFd().add(made)
    local Host = HostScreen()
    Host.install()
    Host.after_repaint = pictures
    Host.copied = function(text)
        local c = viewer()
        if c then tell(c, { t = "copied", text = text }) end
    end
    local UIManager = require("ui/uimanager")
    UIManager:insertZMQ(poll)
    UIManager:preventStandby()
    return true
end

function HostServer.stop()
    if not listener then return end
    local UIManager = require("ui/uimanager")
    HostScreen().after_repaint, HostScreen().copied = nil, nil
    HostScreen().closeAll()
    for socket_ in pairs(awaited) do WakeFd().remove(socket_) end
    awaited = {}
    for _, c in ipairs(clients) do c.socket:close() end
    listener:close()
    listener, clients, key = nil, nil, nil
    UIManager.ZMQ_TIMEOUT = 50 * 1000
    UIManager:removeZMQ(poll)
    UIManager:allowStandby()
end

return HostServer
