-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The way to Telegram: calls in a process of their own, so the screen never waits, over TLS that is checked.

    Net.job(work, done, about)      work() runs beside UniOS; done(result) or done(nil, why). Returns a job with :stop()
                                    about = { owner =, title =, step =, read =, … }: what the Task manager says of it (apps/kos/work.lua)
    Net.calls(token, list)          -> { { code =, data =, date = }, … }, stops at the first that fails (inside a job)
    Net.fetch(token, file_id, path) -> true, or nil and why (inside a job)

The key is part of every address, so no address and no library error leaves this file: errors are "network", "tls",
"time" or a number from Telegram. Without certificates to check against, nothing is sent.
]]
local Net = {}

Net.HOST = "https://api.telegram.org"
Net.MAX_FILE = 20 * 1024 * 1024 -- Telegram gives bots no larger files

-- For the tests only, and only on this machine: a stand-in for Telegram.
local stand_in = os.getenv("UNIOS_TELEGRAM_STANDIN")
if stand_in and stand_in:find("^http://127%.0%.0%.1:%d+$") then Net.HOST = stand_in end

---------------------------------------------------------------- certificates

Net.BUNDLES = { "/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt", "/etc/ssl/cert.pem" }
Net.ANDROID = { "/apex/com.android.conscrypt/cacerts", "/system/etc/security/cacerts" }

--- A file with the certificates that this device trusts. Android has them one by one; `dir` keeps the joined file.
function Net.trusted(dir)
    if Net.cafile then return Net.cafile end
    local lfs = require("libs/libkoreader-lfs")
    for _, p in ipairs(Net.BUNDLES) do
        if lfs.attributes(p, "mode") == "file" then Net.cafile = p return p end
    end
    for _, from in ipairs(Net.ANDROID) do
        if lfs.attributes(from, "mode") == "directory" then
            local parts = {}
            for name in lfs.dir(from) do
                local f = name:find("^%x+%.%d+$") and io.open(from .. "/" .. name, "rb")
                if f then
                    local pem = f:read("*a"):match("%-%-%-%-%-BEGIN CERTIFICATE%-%-%-%-%-.-%-%-%-%-%-END CERTIFICATE%-%-%-%-%-")
                    f:close()
                    if pem then parts[#parts + 1] = pem end
                end
            end
            if #parts > 0 then
                local path = dir .. "/trusted.pem"
                local f = io.open(path, "wb")
                if not f then return nil end
                f:write(table.concat(parts, "\n"), "\n")
                f:close()
                Net.cafile = path
                return path
            end
        end
    end
end

--- Does the certificate name this host? One star stands for one part, at the start only.
function Net.names(cert, host)
    host = host:lower()
    local san = (cert:extensions() or {})["2.5.29.17"]
    for _, name in ipairs(san and san.dNSName or {}) do
        name = name:lower()
        if name == host then return true end
        if name:sub(1, 2) == "*." and host:match("^[^%.]+(%..+)$") == name:sub(2) then return true end
    end
    return false
end

--- LuaSec's own https checks nothing by default and never the name, and the key would go to whoever answers.
local function tls(cafile, timeout, state)
    return function()
        local socket, ssl = require("socket"), require("ssl")
        local try = socket.newtry(function() end)
        local conn = { sock = try(socket.tcp()) }
        function conn:settimeout() return self.sock:settimeout(timeout) end
        function conn:connect(host, port)
            self.sock:settimeout(15)
            try(self.sock:connect(host, port))
            state.tls = true
            self.sock = try(ssl.wrap(self.sock, { mode = "client", protocol = "any", verify = "peer", cafile = cafile,
                options = { "all", "no_sslv2", "no_sslv3", "no_tlsv1", "no_tlsv1_1" } }))
            self.sock:sni(host)
            self.sock:settimeout(15)
            try(self.sock:dohandshake())
            local cert = self.sock:getpeercertificate()
            try(cert and self.sock:getpeerverification() and Net.names(cert, host) or nil, "name")
            state.tls = nil
            self.sock:settimeout(timeout)
            for name, method in pairs(getmetatable(self.sock).__index) do
                if type(method) == "function" and name ~= "settimeout" then
                    self[name] = function(c, ...) return method(c.sock, ...) end
                end
            end
            return 1
        end
        function conn:close() return self.sock:close() end
        return conn
    end
end
Net.tls = tls -- apps/kos/drive.lua sends its key over the same checked way

---------------------------------------------------------------- one request

local MONTHS = { Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6, Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12 }

--- "Wed, 23 Dec 2026 13:40:42 GMT" -> seconds since 1970, in any time zone of the phone.
function Net.httpDate(s)
    local d, mon, y, h, m, sec = tostring(s or ""):match("(%d+) (%a+) (%d+) (%d+):(%d+):(%d+) GMT")
    if not d or not MONTHS[mon] then return end
    y, mon, d = tonumber(y), MONTHS[mon], tonumber(d)
    if mon <= 2 then y, mon = y - 1, mon + 12 end
    local days = 365 * y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + math.floor((153 * (mon - 3) + 2) / 5) + d - 719469
    return days * 86400 + h * 3600 + m * 60 + sec
end

--- -> code, headers; or nil and "network", "tls" or "certificates".
local function request(url, body, kind, sink, timeout)
    local http, ltn12 = require("socket.http"), require("ltn12")
    local state, create = {}, nil
    if url:find("^https:") then
        if not Net.cafile then return nil, "certificates" end
        create = tls(Net.cafile, timeout, state)
    end
    local fine, ok, code, headers = pcall(http.request, {
        url = url:gsub("^(https://[^/:]+)/", "%1:443/"), method = body and "POST" or "GET", create = create, redirect = false,
        source = body and ltn12.source.string(body) or nil, sink = sink,
        headers = body and { ["Content-Type"] = kind, ["Content-Length"] = tostring(#body) } or nil,
    })
    if not fine or not ok or type(code) ~= "number" then return nil, state.tls and "tls" or "network" end
    return code, headers
end

local function multipart(params, file)
    local f = io.open(file.path, "rb")
    if not f then return end
    local bytes = f:read("*a")
    f:close()
    local edge = "unios" .. tostring(os.time()) .. tostring(math.random(1e9))
    local out = {}
    for k, v in pairs(params) do
        out[#out + 1] = ("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n"):format(edge, k, tostring(v))
    end
    out[#out + 1] = ("--%s\r\nContent-Disposition: form-data; name=\"%s\"; filename=\"screen.png\"\r\nContent-Type: image/png\r\n\r\n"):format(edge, file.field)
    out[#out + 1] = bytes
    out[#out + 1] = "\r\n--" .. edge .. "--\r\n"
    return table.concat(out), "multipart/form-data; boundary=" .. edge
end

-- Only what fits through the pipe between two processes: JSON's null is a function here.
local function plain(v)
    if type(v) ~= "table" then return (type(v) == "string" or type(v) == "number" or type(v) == "boolean") and v or nil end
    local out = {}
    for k, x in pairs(v) do out[k] = plain(x) end
    return out
end

--- One call. -> { code, data (what Telegram's "result" holds), date, retry } or { error }
function Net.call(token, c)
    local JSON = require("json")
    local body, kind
    if c.file then
        body, kind = multipart(c.params, c.file)
        if not body then return { error = "file" } end
    else
        body, kind = JSON.encode(c.params or {}), "application/json"
        if body == "[]" then body = "{}" end
    end
    local sink = {}
    local wait = c.params and c.params.timeout or 0
    local code, headers = request(Net.HOST .. "/bot" .. token .. "/" .. c.method, body, kind,
        require("ltn12").sink.table(sink), wait + (c.file and 90 or 20))
    if not code then return { error = headers } end
    local fine, answer = pcall(JSON.decode, table.concat(sink))
    if not fine or type(answer) ~= "table" then return { code = code, error = "answer" } end
    local more = type(answer.parameters) == "table" and answer.parameters or {}
    return { code = code, ok = answer.ok == true, data = plain(answer.result), date = Net.httpDate(headers and headers.date),
        retry = tonumber(more.retry_after) }
end

function Net.calls(token, list)
    local out = {}
    for i, c in ipairs(list) do
        out[i] = Net.call(token, c)
        -- a call that Telegram refuses (400) will be refused again; one that never arrived is kept for later
        if out[i].error and out[i].error ~= "file" or out[i].code == 429 or out[i].code == 401 or (out[i].code or 0) >= 500 then break end
    end
    return out
end

--- Fetches a file that was sent to the bot. It gets its name only when it is whole.
function Net.fetch(token, file_id, path)
    local got = Net.call(token, { method = "getFile", params = { file_id = file_id } })
    local from = got.ok and type(got.data) == "table" and got.data.file_path
    if type(from) ~= "string" or from:find("%.%.") or not from:find("^[%w_%-%./]+$") then return nil, got.error or "file" end
    local f = io.open(path .. ".part", "wb")
    if not f then return nil, "file" end
    local size = 0
    local code, why = request(Net.HOST .. "/file/bot" .. token .. "/" .. from, nil, nil, function(chunk)
        if chunk then
            size = size + #chunk
            if size > Net.MAX_FILE then return nil, "size" end
            f:write(chunk)
        end
        return 1
    end, 60)
    f:close()
    if code ~= 200 or not os.rename(path .. ".part", path) then
        os.remove(path .. ".part")
        return nil, size > Net.MAX_FILE and "size" or code and "file" or why
    end
    return true
end

---------------------------------------------------------------- beside UniOS

-- The program that called Net.job, by the folder of its plugin.
local function caller()
    for level = 3, 8 do
        local i = debug.getinfo(level, "S")
        local id = i and i.source:match("([%w_]+)%.koplugin/")
        if id then return id end
    end
end

function Net.job(work, done, about)
    local ffiutil, buffer = require("ffi/util"), require("string.buffer")
    local UIManager = require("ui/uimanager")
    local pid, fd = ffiutil.runInSubProcess(function(_pid, out)
        local fine, res, why = pcall(work)
        if not fine then res, why = nil, "error" end -- the text of an error may hold an address
        ffiutil.writeToFD(out, buffer.encode({ res = res, why = why }), true)
    end, true)
    local job = {}
    about = about or {}
    about.owner = about.owner or caller()
    about.pid = pid
    local told = pid and about.owner and not about.hidden and require("apps/kos/work").start(about)
    if not pid then
        UIManager:nextTick(function() if not job.stopped then done(nil, "process") end end)
        function job.stop() job.stopped = true end
        return job
    end
    local waited = 0
    local function read()
        local text = ffiutil.readAllFromFD(fd)
        fd = nil
        local fine, t = pcall(buffer.decode, text)
        job.answer = fine and type(t) == "table" and t or { why = "process" }
    end
    local function look()
        local over = ffiutil.isSubProcessDone(pid)
        if fd and (over or ffiutil.getNonBlockingReadSize(fd) ~= 0) then read() end
        if job.answer and not job.stopped and not job.told then
            job.told = true
            done(job.answer.res, job.answer.why)
        end
        if over then
            if told then told:finish() end
            return
        end
        -- quick at first, for an answer that is there at once; then once a second
        waited = waited + 1
        UIManager:scheduleIn((job.answer or job.stopped) and 0.2 or waited < 8 and 0.15 or 1, look)
    end
    function job.stop()
        if job.stopped then return end
        job.stopped = true
        ffiutil.terminateSubProcess(pid)
        if told then told:finish() end
    end
    UIManager:scheduleIn(0.1, look)
    return job
end

return Net
