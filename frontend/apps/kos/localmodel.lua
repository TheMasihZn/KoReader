-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The language model inside this APK (`apps/kos/localmodel.lua`).

    local LocalModel = require("apps/kos/localmodel")
    LocalModel.start()                       -- unpacks it the first time, then starts its server; safe to repeat
    local state, detail = LocalModel.state() -- "ready" | "starting" | "unpacking", percent | ...
    LocalModel.stop()                        -- ends the server and frees its memory

The Android side (org/koreader/launcher/ai/LocalModel.kt) runs llama.cpp's server at LocalModel.ENDPOINT.
Another model is used when a .gguf file lies in Q/.q/models/llm/ (the newest one wins). On the desktop, or in
an APK without the model, the state is "none" and every call does nothing.

    LocalModel.stream{ … }               -- any server's answer, word by word, beside the screen: see there

LocalModel.commands is the same for UniOS's own small model, which only turns sentences into commands of the screen
(apps/kos/quisentence.lua). Its file lies in Q/.q/models/commands/; without one its state is "none".
]]

local _ = require("gettext")
local T = require("ffi/util").template

local LocalModel = {
    ENDPOINT = "http://127.0.0.1:8080/v1/chat/completions",
    -- the small local model writes a few words a second, so it keeps an answer short
    MAX_TOKENS = 512,
}
LocalModel.commands = { ENDPOINT = "http://127.0.0.1:8081/v1/chat/completions" }

--- Replaceable for tests: { status = fn() -> string|nil, start = fn(), stop = fn() }
LocalModel._device = nil

local function jniCall(method, sig, returns_string)
    local ok, android = pcall(require, "android")
    if not (ok and android and android.app and android.app.activity and android.jni) then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env = jni.env
        local cls = env[0].GetObjectClass(env, android.app.activity.clazz)
        local mid = env[0].GetMethodID(env, cls, method, sig)
        env[0].DeleteLocalRef(env, cls)
        if mid == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        if returns_string then
            local s = env[0].CallObjectMethod(env, android.app.activity.clazz, mid)
            if s == nil then return nil end
            local text = jni:to_string(s)
            env[0].DeleteLocalRef(env, s)
            return text
        end
        env[0].CallVoidMethod(env, android.app.activity.clazz, mid)
        return true
    end)
end

-- name: how the Android side calls this model
local function addCalls(model, name)
    local function device()
        return model._device or {
            status = function() return jniCall(name .. "Status", "()Ljava/lang/String;", true) end,
            start = function() return jniCall(name .. "Start", "()V") end,
            stop = function() return jniCall(name .. "Stop", "()V") end,
        }
    end

    --- "none", "off", "unpacking" (percent), "nospace" (MB missing), "starting", "ready" or "failed" (reason).
    function model.state()
        local status = device().status()
        if type(status) ~= "string" or status == "" then return "none" end
        local state, detail = status:match("^(%S+)%s*(.*)$")
        return state or "none", detail ~= "" and detail or nil
    end

    function model.start() device().start() end
    function model.stop() device().stop() end

    --- What to tell the user when the model can't answer yet; nil when it can (or when there is none to wait for).
    function model.waitText()
        local state, detail = model.state()
        if state == "unpacking" then
            return T(_("The model on this phone is being unpacked (%1%). This happens once."), detail or "0")
        elseif state == "starting" or state == "off" then
            return _("The model on this phone is starting. Ask again in a few seconds.")
        elseif state == "nospace" then
            return T(_("The model on this phone needs %1 MB more free storage."), detail or "?")
        elseif state == "failed" then
            return T(_("The model on this phone did not start: %1"), detail or "?")
        end
        return nil
    end
end

--- Asks the model's server; runs in a subprocess, so it returns text only: "+" and the answer, or "-" and why not.
function LocalModel.ask(endpoint, body)
    local JSON = require("json")
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socketutil = require("socketutil")
    local sink = {}
    socketutil:set_timeout(180, 180) -- a phone reads the question for a while before its first word
    local ok, code = http.request{
        url = endpoint, method = "POST",
        headers = { ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#body) },
        source = ltn12.source.string(body), sink = ltn12.sink.table(sink),
    }
    socketutil:reset_timeout()
    if not ok or code ~= 200 then return "-" .. tostring(code) end
    local fine, data = pcall(JSON.decode, table.concat(sink))
    local answer = fine and type(data) == "table" and data.choices and data.choices[1]
        and data.choices[1].message and data.choices[1].message.content
    return type(answer) == "string" and "+" .. answer or "-" .. _("could not read the answer")
end

--- What a server has sent so far, as text. It comes in any pieces: `so` = { rest = "", text = "", raw = "" } is kept from piece to piece.
-- Servers that stream send lines "data: {…}"; one that doesn't sends one JSON, which is read at the end (LocalModel.whole).
function LocalModel.words(so, piece)
    so.raw = not so.streams and (so.raw or "") .. piece or nil
    so.rest = (so.rest or "") .. piece
    local JSON = require("json")
    while true do
        local line, rest = so.rest:match("^([^\n]*)\n(.*)$")
        if not line then break end
        so.rest = rest
        if line:find("^data:%s*%[DONE%]") then so.over = true end
        local data = line:match("^data:%s*(%b{})")
        if data then
            so.streams = true
            local ok, t = pcall(JSON.decode, data)
            local c = ok and type(t) == "table" and type(t.choices) == "table" and t.choices[1]
            local more = type(c) == "table" and type(c.delta) == "table" and c.delta.content
            if type(more) == "string" then so.text = (so.text or "") .. more end
        end
    end
    return so.text or ""
end

--- The answer in a JSON that came whole; nil: there is none.
function LocalModel.whole(raw)
    local ok, t = pcall(require("json").decode, raw)
    local c = ok and type(t) == "table" and type(t.choices) == "table" and t.choices[1]
    local answer = type(c) == "table" and type(c.message) == "table" and c.message.content
    return type(answer) == "string" and answer or nil
end

local number = 0
--- Asks a server in a process of its own, so that the screen goes on (functions/answerStream.function).
-- o: url, body, headers, owner and title (apps/kos/work.lua), told(text) each time there is more of the answer, done(text) or done(nil, why),
-- whole(raw) reads an answer that came in one piece. Returns a job: job.stop() ends the server's work too, and done is not called.
function LocalModel.stream(o)
    local UIManager = require("ui/uimanager")
    number = number + 1
    local path = ("%s/cache/answer-%d.part"):format(require("datastorage"):getDataDir(), number)
    os.remove(path)
    local file, so, over = nil, {}, false
    local job, look
    local function finish(text, why, silent)
        if over then return end
        over = true
        UIManager:unschedule(look)
        if file then file:close() end
        os.remove(path)
        if not silent then o.done(text, why) end
    end
    local function read()
        file = file or io.open(path, "rb")
        if not file then return end
        file:seek("cur", 0) -- it has grown since its end was seen
        local piece = file:read("*a")
        if piece == "" or not piece then return end
        local before = so.text
        LocalModel.words(so, piece)
        if so.over and so.text then finish(so.text) elseif so.text ~= before and o.told then o.told(so.text) end
    end
    function look()
        read()
        if not over then UIManager:scheduleIn(0.2, look) end
    end
    local stop
    job = require("apps/kos/telegramnet").job(function()
        local f = assert(io.open(path, "wb"))
        f:setvbuf("no")
        local ltn12, socketutil = require("ltn12"), require("socketutil")
        socketutil:set_timeout(180, 600) -- a phone reads the question for a while before its first word
        local headers = { ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#o.body) }
        for k, v in pairs(o.headers or {}) do headers[k] = v end
        local ok, code, _h, status = require(o.url:find("^https:") and "ssl.https" or "socket.http").request{
            url = o.url, method = "POST", headers = headers, source = ltn12.source.string(o.body),
            sink = function(piece)
                if piece then f:write(piece) end
                return 1
            end,
        }
        f:close()
        return { code = ok and tonumber(code), why = tostring(status or code or "") }
    end, function(r, why)
        if over then return end
        read()
        if not (r and r.code) then return finish(nil, r and r.why or why) end
        if r.code ~= 200 then return finish(nil, T(_("server answered %1"), r.why ~= "" and r.why or r.code)) end
        local text = so.streams and so.text or (o.whole or LocalModel.whole)(so.raw or "")
        if text then finish(text) else finish(nil, _("could not read the answer")) end
    end, { owner = o.owner, title = o.title, step = _("thinking"), state = "calculating", stop = function() -- in the Task manager
        stop()
        finish(nil, _("Stopped."))
    end })
    stop = job.stop
    function job.stop()
        stop()
        finish(nil, nil, true)
    end
    if not over then UIManager:scheduleIn(0.2, look) end
    return job
end

addCalls(LocalModel, "localModel")
addCalls(LocalModel.commands, "commandModel")

return LocalModel
