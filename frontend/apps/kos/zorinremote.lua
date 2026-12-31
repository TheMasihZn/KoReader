-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
ZorinRemote: Pure-Lua touch-transfer & desktop screen bridge for controlling Zorin OS / Linux / Windows
computers directly from UniOS on Android and viewing the live computer screen inside Android.

 pairs with `tools/corridor/zorin_host.py` (or `Q/zorin/host.json` auto-discovery).
 Integrates with `TouchCache` so every tap/drag renders an immediate cached optimistic response
 frame at t = 0 ms before the remote desktop frame delta arrives.

Pure Lua 5.1-5.4 / LuaJIT, zero UI dependencies.
]]

local ZorinRemote = {}

ZorinRemote.DEFAULT_PORT = 8794
ZorinRemote.HOST_DESC_REL = "zorin/host.json"

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function jsonEscape(s)
    s = tostring(s or "")
    local map = {
        ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b',
        ['\f'] = '\\f', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t',
    }
    return '"' .. s:gsub('[%z\1-\31"\\]', function(c)
        return map[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

--- Normalizes an IP, hostname, or URL into `http://<host>:<port>`.
function ZorinRemote.normalizeHost(input, default_port)
    local s = trim(input)
    if s == "" then return nil, "empty host" end
    local port = tonumber(default_port) or ZorinRemote.DEFAULT_PORT
    if not s:match("^https?://") then
        s = "http://" .. s
    end
    s = s:gsub("/+$", "")
    local scheme, hostpart = s:match("^(https?://)([^/]+)$")
    if not scheme or not hostpart then
        return nil, "invalid host"
    end
    -- Append default port if none given (IPv4 / hostname)
    if not hostpart:match(":%d+$") and not hostpart:match("%]:%d+$") then
        hostpart = string.format("%s:%d", hostpart, port)
    end
    return scheme .. hostpart
end

--- Maps a touch `(px, py)` inside an Android viewport `{ x, y, w, h }` (with optional remote
-- desktop aspect ratio `remote_w, remote_h` letterboxed inside the viewport) to normalized
-- `[0, 1]` desktop coordinates `(u, v)`.
function ZorinRemote.touchToNormalized(px, py, vp_x, vp_y, vp_w, vp_h, remote_w, remote_h)
    vp_w = math.max(1, tonumber(vp_w) or 1)
    vp_h = math.max(1, tonumber(vp_h) or 1)
    local rx = vp_x or 0
    local ry = vp_y or 0
    local rw = vp_w
    local rh = vp_h

    if remote_w and remote_h and remote_w > 0 and remote_h > 0 then
        local scale = math.min(vp_w / remote_w, vp_h / remote_h)
        rw = remote_w * scale
        rh = remote_h * scale
        rx = rx + (vp_w - rw) * 0.5
        ry = ry + (vp_h - rh) * 0.5
    end

    local u = clamp(((tonumber(px) or rx) - rx) / math.max(1, rw), 0, 1)
    local v = clamp(((tonumber(py) or ry) - ry) / math.max(1, rh), 0, 1)
    return u, v
end

--- Encodes a touch/keyboard transfer event as compact JSON for `/input`.
-- Supported `kind`: `"tap"`, `"right_click"`, `"double_click"`, `"drag"`, `"scroll"`, `"text"`, `"key"`.
function ZorinRemote.encodeEvent(ev)
    ev = ev or {}
    local kind = tostring(ev.kind or "tap")
    local fields = {
        '"kind":' .. jsonEscape(kind),
    }
    if ev.u ~= nil then fields[#fields + 1] = string.format('"u":%.6f', clamp(tonumber(ev.u) or 0, 0, 1)) end
    if ev.v ~= nil then fields[#fields + 1] = string.format('"v":%.6f', clamp(tonumber(ev.v) or 0, 0, 1)) end
    if ev.u2 ~= nil then fields[#fields + 1] = string.format('"u2":%.6f', clamp(tonumber(ev.u2) or 0, 0, 1)) end
    if ev.v2 ~= nil then fields[#fields + 1] = string.format('"v2":%.6f', clamp(tonumber(ev.v2) or 0, 0, 1)) end
    if ev.dx ~= nil then fields[#fields + 1] = string.format('"dx":%d', math.floor(tonumber(ev.dx) or 0)) end
    if ev.dy ~= nil then fields[#fields + 1] = string.format('"dy":%d', math.floor(tonumber(ev.dy) or 0)) end
    if ev.button ~= nil then fields[#fields + 1] = string.format('"button":%d', math.floor(tonumber(ev.button) or 1)) end
    if ev.text ~= nil then fields[#fields + 1] = '"text":' .. jsonEscape(ev.text) end
    if ev.key ~= nil then fields[#fields + 1] = '"key":' .. jsonEscape(ev.key) end
    return "{" .. table.concat(fields, ",") .. "}"
end

--- Builds the frame-capture URL (`/frame.png?max_w=<w>`) for `zorin_host.py`.
function ZorinRemote.buildFrameUrl(host_input, max_w)
    local base, err = ZorinRemote.normalizeHost(host_input)
    if not base then return nil, err end
    local w = math.max(240, math.floor(tonumber(max_w) or 960))
    return string.format("%s/frame.png?max_w=%d", base, w)
end

--- Builds an HTTP POST request spec `{ url, method, headers, body }` for sending touch/key input.
function ZorinRemote.buildInputRequest(host_input, ev, token)
    local base, err = ZorinRemote.normalizeHost(host_input)
    if not base then return nil, err end
    local body = ZorinRemote.encodeEvent(ev)
    local headers = {
        ["Content-Type"] = "application/json",
        ["Content-Length"] = tostring(#body),
    }
    if trim(token) ~= "" then
        headers["X-Zorin-Token"] = trim(token)
    end
    return {
        url = base .. "/input",
        method = "POST",
        headers = headers,
        body = body,
    }
end

--- Parses `Q/zorin/host.json` written by `zorin_host.py` for zero-config LAN discovery.
function ZorinRemote.parseHostDescriptor(raw_json)
    if type(raw_json) ~= "string" or trim(raw_json) == "" then return nil end
    local host = raw_json:match('"host"%s*:%s*"([^"]+)"')
    local port = tonumber(raw_json:match('"port"%s*:%s*(%d+)'))
    local token = raw_json:match('"token"%s*:%s*"([^"]*)"')
    local sw = tonumber(raw_json:match('"screen_w"%s*:%s*(%d+)'))
    local sh = tonumber(raw_json:match('"screen_h"%s*:%s*(%d+)'))
    if not host then return nil end
    local url = ZorinRemote.normalizeHost(host, port)
    return {
        url = url,
        host = host,
        port = port or ZorinRemote.DEFAULT_PORT,
        token = token or "",
        screen_w = sw or 1920,
        screen_h = sh or 1080,
    }
end

return ZorinRemote
