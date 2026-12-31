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

LocalModel.commands is the same for UniOS's own small model, which only turns sentences into commands of the screen
(apps/kos/quisentence.lua). Its file lies in Q/.q/models/commands/; without one its state is "none".
]]

local _ = require("gettext")
local T = require("ffi/util").template

local LocalModel = {
    ENDPOINT = "http://127.0.0.1:8080/v1/chat/completions",
    -- an answer blocks the screen while it is written, so the small local model keeps it short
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

addCalls(LocalModel, "localModel")
addCalls(LocalModel.commands, "commandModel")

return LocalModel
