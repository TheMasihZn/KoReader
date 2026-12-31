-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Q on Google Drive, from UniOS itself: no Termux and no rclone. Every function here waits for the network, so it runs inside
Net.job (apps/kos/telegramnet.lua), beside UniOS. Its TLS is the checked one of that file.

    Drive.account()                          -> { client_id, client_secret, refresh_token } or nil
    Drive.guest()                            -> true: the user stays a guest, nothing goes to Google or comes from it
    Drive.key(folders)                       -> { client_id, client_secret }: UniOS's name at Google, the same on every device. It comes
                                                with the base (google.json in the program folder), never from the public repository;
                                                Google's own file client_secret….json in one of the folders does as well
    Drive.link(client, port, verifier)       -> the address where the user says yes; Drive.answer(server, …) waits for the answer
    Drive.access(account)                    -> access key, seconds it lasts
    Drive.list(access, folder)               -> { { id =, name =, size =, md5 =, about = }, … }
    Drive.place(access)                      -> { from = folder ids, packages, settings, record = folder id }
    Drive.fetch(access, file, part)          -> true; goes on where `part` ends
    Drive.put(access, folder, name, path, o) -> true; o.id replaces that file, o.about is its description

All answer nil and why: "network", "tls", "certificates", "signin" (sign in again), "full" (the phone), "changed", or a number of Google.
The key never appears in an answer or a log. It stays on this device: apps/kos/qsettings.lua does not carry it.
]]
local Net = require("apps/kos/telegramnet")

local Drive = { SETTING = "kos_drive", GUEST = "kos_drive_guest", KEY = "google.json" }

Drive.API, Drive.TOKEN, Drive.CONSENT = "https://www.googleapis.com", "https://oauth2.googleapis.com/token", "https://accounts.google.com/o/oauth2/v2/auth"
Drive.SCOPE = "https://www.googleapis.com/auth/drive" -- all of Drive: the narrower ones do not see what another program put there
Drive.FOLDER = "application/vnd.google-apps.folder"

-- For the tests only, and only on this machine: a stand-in for Google.
local stand_in = os.getenv("UNIOS_DRIVE_STANDIN")
if stand_in and stand_in:find("^http://127%.0%.0%.1:%d+$") then Drive.API, Drive.TOKEN, Drive.CONSENT = stand_in, stand_in .. "/token", stand_in .. "/consent" end

local function esc(s) return (tostring(s):gsub("[^%w%-%._~]", function(c) return ("%%%02X"):format(c:byte()) end)) end
Drive.escape = esc

local function form(t)
    local out = {}
    for k, v in pairs(t) do out[#out + 1] = esc(k) .. "=" .. esc(v) end
    table.sort(out)
    return table.concat(out, "&")
end

---------------------------------------------------------------- one request

--- o: { url, method, access, headers, body or source + length, sink } -> code, headers; or nil and why. Without a sink the third is the body.
local function request(o)
    local http, ltn12 = require("socket.http"), require("ltn12")
    local state, create, url = {}, nil, o.url
    if url:find("^https:") then
        if not Net.cafile then return nil, "certificates" end
        create = Net.tls(Net.cafile, 30, state)
        url = url:gsub("^(https://[^/:]+)/", "%1:443/")
    end
    local headers, text = {}, {}
    for k, v in pairs(o.headers or {}) do headers[k] = v end
    if o.access then headers.Authorization = "Bearer " .. o.access end
    if o.body or o.source then headers["Content-Length"] = tostring(o.length or #o.body) end
    local fine, ok, code, got = pcall(http.request, { url = url, method = o.method or "GET", create = create, redirect = false, headers = headers,
        source = o.source or o.body and ltn12.source.string(o.body) or nil, sink = o.sink or ltn12.sink.table(text) })
    if not fine or not ok or type(code) ~= "number" then return nil, state.tls and "tls" or "network" end
    return code, got, table.concat(text)
end

local function json(o)
    local code, got, text = request(o)
    if not code then return nil, got end
    if code == 401 then return nil, "signin" end
    if code < 200 or code > 299 then return nil, code end
    local JSON = require("json")
    local fine, t = pcall(JSON.decode, text, JSON.decode.simple)
    if not fine or type(t) ~= "table" then return nil, "network" end
    return t, got
end

---------------------------------------------------------------- the account

function Drive.account()
    local a = G_reader_settings:readSetting(Drive.SETTING)
    return type(a) == "table" and a.refresh_token and a or nil
end

function Drive.guest() return not Drive.account() and G_reader_settings:isTrue(Drive.GUEST) end

--- Pure: the two values out of Google's file, or nil.
function Drive.readKey(text)
    if not text:find('"installed"', 1, true) then return nil end
    local id, secret = text:match('"client_id"%s*:%s*"([%w%-%._]+)"'), text:match('"client_secret"%s*:%s*"([%w%-_]+)"')
    return id and secret and { client_id = id, client_secret = secret } or nil
end

function Drive.key(folders)
    local lfs = require("libs/libkoreader-lfs")
    local own = io.open(Drive.KEY, "rb")
    if own then
        local key = Drive.readKey(own:read(20000) or "")
        own:close()
        if key then return key end
    end
    for _, dir in ipairs(folders) do
        if lfs.attributes(dir, "mode") == "directory" then
            for name in lfs.dir(dir) do
                local f = name:find("^client_secret.*%.json$") and io.open(dir .. "/" .. name, "rb")
                if f then
                    local key = Drive.readKey(f:read(20000) or "")
                    f:close()
                    if key then return key end
                end
            end
        end
    end
end

local function base64url(bytes)
    return (require("ffi/sha2").bin_to_base64(bytes):gsub("%+", "-"):gsub("/", "_"):gsub("=", ""))
end

--- 32 bytes nobody can guess.
function Drive.random()
    local f = assert(io.open("/dev/urandom", "rb"))
    local s = f:read(32)
    f:close()
    return base64url(s)
end

function Drive.link(client, port, verifier, state)
    local sha2 = require("ffi/sha2")
    return Drive.CONSENT .. "?" .. form{ client_id = client.client_id, redirect_uri = "http://127.0.0.1:" .. port, response_type = "code", scope = Drive.SCOPE,
        access_type = "offline", prompt = "consent", state = state, code_challenge_method = "S256", code_challenge = base64url(sha2.hex_to_bin(sha2.sha256(verifier))) }
end

--- Waits for the browser, at most `seconds`. -> { client_id, client_secret, refresh_token }
function Drive.answer(server, client, port, verifier, state, seconds)
    local till, code, why = os.time() + seconds, nil, nil
    server:settimeout(1)
    while not code and not why and os.time() < till do
        local c = server:accept()
        if c then
            c:settimeout(2)
            local line = c:receive("*l") or ""
            repeat local more = c:receive("*l") until not more or more == ""
            local query = line:match("^GET /%?(%S+)")
            local function value(k) return query and (("&" .. query):match("&" .. k .. "=([^&]*)") or ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end) or "" end
            -- only the answer to this very question counts; the browser also asks for its little picture
            if value("state") == state then
                if value("code") ~= "" then code = value("code") else why = "refused" end
            end
            local text = code and "UniOS is connected to Google Drive. Go back to UniOS." or "UniOS is not connected. Go back to UniOS and try again."
            c:send("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n<meta name=viewport content='width=device-width'><p style='font:20px sans-serif;margin:2em'>" .. text)
            c:close()
        end
    end
    server:close()
    if not code then return nil, why or "time" end
    local t, err = json{ url = Drive.TOKEN, method = "POST", headers = { ["Content-Type"] = "application/x-www-form-urlencoded" },
        body = form{ client_id = client.client_id, client_secret = client.client_secret, code = code, code_verifier = verifier, grant_type = "authorization_code", redirect_uri = "http://127.0.0.1:" .. port } }
    if not t then return nil, err end
    if type(t.refresh_token) ~= "string" then return nil, "signin" end
    return { client_id = client.client_id, client_secret = client.client_secret, refresh_token = t.refresh_token }
end

function Drive.access(account)
    local t, why = json{ url = Drive.TOKEN, method = "POST", headers = { ["Content-Type"] = "application/x-www-form-urlencoded" },
        body = form{ client_id = account.client_id, client_secret = account.client_secret, refresh_token = account.refresh_token, grant_type = "refresh_token" } }
    if not t then return nil, why == 400 and "signin" or why end -- 400: taken back, or too old
    return t.access_token, tonumber(t.expires_in) or 3600
end

---------------------------------------------------------------- folders and files

local function search(access, q, fields)
    local out, page = {}, nil
    repeat
        local t, why = json{ access = access, url = Drive.API .. "/drive/v3/files?" .. form{ q = q .. " and trashed=false", pageSize = 1000, pageToken = page or "", orderBy = "modifiedTime desc",
            supportsAllDrives = "true", includeItemsFromAllDrives = "true", fields = "nextPageToken,files(" .. fields .. ")" } }
        if not t then return nil, why end
        for _, f in ipairs(t.files or {}) do out[#out + 1] = f end
        page = t.nextPageToken
    until not page
    return out
end

--- The files of a folder; of several with one name only the newest.
function Drive.list(access, folder)
    local files, why = search(access, ("'%s' in parents and mimeType!='%s'"):format(folder, Drive.FOLDER), "id,name,size,md5Checksum,description")
    if not files then return nil, why end
    local out, seen = {}, {}
    for _, f in ipairs(files) do
        if not seen[f.name] and f.md5Checksum then
            seen[f.name] = true
            out[#out + 1] = { id = f.id, name = f.name, size = tonumber(f.size) or 0, md5 = f.md5Checksum, about = f.description or "" }
        end
    end
    return out
end

local function folder(access, name, parent, mark)
    local t, why = json{ access = access, method = "POST", url = Drive.API .. "/drive/v3/files?supportsAllDrives=true&fields=id", headers = { ["Content-Type"] = "application/json" },
        body = require("json").encode{ name = name, mimeType = Drive.FOLDER, parents = parent and { parent } or nil, properties = mark and { unios = mark } or nil } }
    if not t then return nil, why end
    return t.id
end

local function child(access, name, parent)
    local found, why = search(access, ("'%s' in parents and name='%s' and mimeType='%s'"):format(parent, name, Drive.FOLDER), "id")
    if not found then return nil, why end
    if found[1] then return found[1].id end
    return folder(access, name, parent)
end

--- Q/packages is found by its mark, wherever Q lies. Packages are taken from every such folder this account can read, because
-- each one is signed. What this device gives goes into the account's own Q only: a folder of somebody else, who may have
-- shared it for that very reason, never gets settings or the record. The first device makes Q and the folders in it when there are none.
function Drive.place(access)
    local found, why = search(access, ("properties has { key='unios' and value='packages' } and mimeType='%s'"):format(Drive.FOLDER), "id,parents,ownedByMe")
    if not found then return nil, why end
    local from, packages, q = {}, nil, nil
    for _, f in ipairs(found) do
        if f.ownedByMe == true and not packages and f.parents and f.parents[1] then
            packages, q = f.id, f.parents[1]
            table.insert(from, 1, f.id)
        else from[#from + 1] = f.id end
    end
    if not packages then
        q, why = child(access, "Q", "root") -- a Q from before is used
        if not q then return nil, why end
        packages, why = folder(access, "packages", q, "packages")
        if not packages then return nil, why end
        table.insert(from, 1, packages)
    end
    local dot, settings, record
    dot, why = child(access, ".q", q)
    if dot then settings, why = child(access, "settings", dot) end
    if settings then record, why = child(access, "masterRecord", q) end
    if not record then return nil, why end
    return { from = from, packages = packages, settings = settings, record = record }
end

--- The packages of all these folders.
function Drive.packages(access, place)
    local out = {}
    for i, id in ipairs(place.from) do
        local files, why = Drive.list(access, id)
        if files then for _, f in ipairs(files) do out[#out + 1] = f end
        elseif i == 1 then return nil, why end -- the own one; another may just have been taken back
    end
    return out
end

local function size(path) return require("libs/libkoreader-lfs").attributes(path, "size") or 0 end

--- Leaves only the first bytes of a file. Rare: only when an error's text was written behind them.
local function cut(path, length)
    local from, to = io.open(path, "rb"), io.open(path .. ".new", "wb")
    local ok = from and to
    while ok and length > 0 do
        local block = from:read(math.min(65536, length))
        ok = block and to:write(block)
        length = length - #(block or "")
    end
    if from then from:close() end
    if to and not to:close() then ok = false end
    if ok and os.rename(path .. ".new", path) then return true end
    os.remove(path .. ".new")
    return false
end

local function md5(path)
    local f = io.open(path, "rb")
    if not f then return end
    local add = require("ffi/sha2").md5()
    for block in function() return f:read(65536) end do add(block) end
    f:close()
    return add()
end
Drive.md5 = md5

--- file: { id, size, md5 }. What is already in `part` is kept, also when this fails.
function Drive.fetch(access, file, part)
    local have = size(part)
    if have > file.size then os.remove(part) have = 0 end
    if have < file.size then
        local f = io.open(part, "ab")
        if not f then return nil, "full" end
        local written, full = have, nil
        local code, why = request{ access = access, url = Drive.API .. "/drive/v3/files/" .. esc(file.id) .. "?alt=media&supportsAllDrives=true",
            headers = have > 0 and { Range = ("bytes=%d-"):format(have) } or nil,
            sink = function(chunk)
                if not chunk then return 1 end
                if not f:write(chunk) then full = true return nil, "full" end
                written = written + #chunk
                return 1
            end }
        if not f:close() then full = true end
        if full then return nil, "full" end
        if not code then return nil, why end
        if code ~= 206 and not (code == 200 and have == 0) then
            -- what came is an error's text, or the file from its beginning: it does not belong behind the rest
            if code == 200 or not cut(part, have) then os.remove(part) end
            return nil, code == 200 and "network" or code == 401 and "signin" or code
        end
        if size(part) < file.size then return nil, "network" end
    end
    if md5(part) ~= file.md5 then
        os.remove(part)
        return nil, "changed"
    end
    return true
end

function Drive.put(access, parent, name, path, o)
    o = o or {}
    local f = io.open(path, "rb")
    if not f then return nil, "file" end
    local length = size(path)
    local code, got = request{ access = access, method = o.id and "PATCH" or "POST",
        url = Drive.API .. "/upload/drive/v3/files" .. (o.id and "/" .. esc(o.id) or "") .. "?uploadType=resumable&supportsAllDrives=true&fields=id",
        headers = { ["Content-Type"] = "application/json; charset=UTF-8", ["X-Upload-Content-Length"] = tostring(length), ["X-Upload-Content-Type"] = "application/octet-stream" },
        body = require("json").encode(o.id and { description = o.about } or { name = name, parents = { parent }, description = o.about }) }
    -- this answer has no text, only the address for the bytes
    local where = code == 200 and got.location
    -- the key goes to Google only
    if not where or where:sub(1, #Drive.API + 1) ~= Drive.API .. "/" then
        f:close()
        return nil, code == 401 and "signin" or code and code ~= 200 and code or code and "network" or got
    end
    local t, why = json{ access = access, method = "PUT", url = where, source = require("ltn12").source.file(f), length = length }
    if not t then return nil, why end
    return true
end

return Drive
