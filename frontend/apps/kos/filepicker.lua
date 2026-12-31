-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Choose files of any type: in Files (apps/kos/choosefile.lua), or with Android's own file picker from any app that offers
files (Drive included).

    FilePicker.pick(folder, function(paths) … end)   -- paths: list, empty when nothing was chosen

A file on the phone's storage is used where it is; anything else is copied into `folder` first
(MainActivity.filePickerOpen/State, launcher input/FilePicker.kt). Where there is no such picker (not
Android, or an APK from before it) KOReader's own file chooser opens instead.
]]

local FilePicker = {
    POLL_S = 0.4,
    bridge = nil, -- set by tests: { open = fn(folder) -> string|nil, state = fn() -> string|nil }
}

--- Calls a MainActivity method that returns a string; nil when this APK does not have it.
local function jniString(method, arg)
    local ok, android = pcall(require, "android")
    if not (ok and type(android) == "table" and android.app and android.app.activity and android.jni) then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env = jni.env
        local activity = android.app.activity.clazz
        local cls = env[0].GetObjectClass(env, activity)
        local mid = env[0].GetMethodID(env, cls, method,
            arg and "(Ljava/lang/String;)Ljava/lang/String;" or "()Ljava/lang/String;")
        env[0].DeleteLocalRef(env, cls)
        if mid == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        local jarg = arg and env[0].NewStringUTF(env, arg)
        local result
        if jarg then
            result = env[0].CallObjectMethod(env, activity, mid, jarg)
            env[0].DeleteLocalRef(env, jarg)
        else
            result = env[0].CallObjectMethod(env, activity, mid)
        end
        if result == nil then return nil end
        local text = jni:to_string(result)
        env[0].DeleteLocalRef(env, result)
        return text
    end)
end

local function bridge()
    return FilePicker.bridge or {
        open = function(folder) return jniString("filePickerOpen", folder) end,
        state = function() return jniString("filePickerState") end,
    }
end

--- "waiting", or "done" and the paths (one per line after the first).
function FilePicker.parse(state)
    local word, rest = tostring(state or ""):match("^(%l+)\n?(.*)$")
    if word ~= "done" then return word or "none" end
    local paths = {}
    for p in rest:gmatch("[^\n]+") do paths[#paths + 1] = p end
    return word, paths
end

local function ownChooser(callback)
    local PathChooser = require("ui/widget/pathchooser")
    require("ui/uimanager"):show(PathChooser:new{
        select_directory = false,
        path = G_reader_settings:readSetting("home_dir") or require("device").home_dir,
        onConfirm = function(path) callback({ path }) end,
    })
end

--- With the Windows look: Files itself, with a button to Android's picker for files in other apps.
function FilePicker.pick(folder, callback)
    local ok, Style = pcall(require, "apps/kos/winstyle")
    if FilePicker.bridge or not (ok and Style.enabled()) then return FilePicker.fromAndroid(folder, callback) end
    require("apps/kos/choosefile").choose({
        mode = "open", multiple = true,
        outside = require("device"):isAndroid() and function() FilePicker.fromAndroid(folder, callback) end or nil,
    }, callback)
end

function FilePicker.fromAndroid(folder, callback)
    local b = bridge()
    if b.open(folder) ~= "waiting" then return ownChooser(callback) end
    local UIManager = require("ui/uimanager")
    local function poll()
        local word, paths = FilePicker.parse(b.state())
        if word == "waiting" then
            UIManager:scheduleIn(FilePicker.POLL_S, poll)
        else
            callback(paths or {})
        end
    end
    UIManager:scheduleIn(FilePicker.POLL_S, poll)
end

return FilePicker
