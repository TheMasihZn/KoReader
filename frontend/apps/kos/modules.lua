-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS from modules: every file that was ever downloaded lies in one folder of the phone, UniOS, and the newest version of
each module that works is used (functions/moduleFolder.function). Android does the work before Lua starts (:modules in
IntellijCommunityAndroid); here is what only Lua can tell, and what the program Modules shows.

    Modules.watch()   -- reader.lua, once: says after some seconds that UniOS runs, so its new modules are good
    Modules.trouble(text) -- the error inbox, for each error of the main loop: UniOS runs, but it may be dead for its user
    Modules.list()    -- { { state =, id =, version =, title =, detail =, key = }, … }; empty where there is no Android

States: base (this UniOS), newbase (a newer APK in the folder), used, new (from the next start on), old, bad (left out, detail
says why), data (a big file), missing (a big file; detail names what is not in the folder). Apps of their own (APKs), detail is the
file: app (installed, this version), appnew (newer than what is installed), appoff (not installed), apprun (Android installs it),
appbad (Android refused; title and why in detail).
]]

local Modules = {}

local WAIT = 8 -- seconds after which a start counts as good
local TRIAL, TROUBLES = 120, 3 -- so many errors while drawing in the first seconds, and the start was no good after all

--- Replaceable for tests: { list = fn() -> text, running = fn(text) -> number, forgive = fn(), folder = fn() -> path }
Modules._device = nil

local function jniCall(method, sig, arg)
    local ok, android = pcall(require, "android")
    if not (ok and android and android.app and android.app.activity and android.jni) then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env, activity = jni.env, android.app.activity.clazz
        local cls = env[0].GetObjectClass(env, activity)
        local mid = env[0].GetMethodID(env, cls, method, sig)
        env[0].DeleteLocalRef(env, cls)
        local result
        if mid ~= nil and arg then
            local s = env[0].NewStringUTF(env, arg)
            result = tonumber(env[0].CallIntMethod(env, activity, mid, s))
            env[0].DeleteLocalRef(env, s)
        elseif mid ~= nil and sig:sub(-1) == "V" then
            env[0].CallVoidMethod(env, activity, mid)
        elseif mid ~= nil then
            local s = env[0].CallObjectMethod(env, activity, mid)
            if s ~= nil then
                result = jni:to_string(s)
                env[0].DeleteLocalRef(env, s)
            end
        end
        if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) return nil end
        return result
    end)
end

local function device()
    return Modules._device or {
        list = function() return jniCall("modulesList", "()Ljava/lang/String;") end,
        running = function(text) return jniCall("modulesRunning", "(Ljava/lang/String;)I", text) end,
        forgive = function() jniCall("modulesForgive", "()V") end,
        folder = function() return jniCall("modulesFolder", "()Ljava/lang/String;") end,
        install = function(path) return jniCall("modulesInstall", "(Ljava/lang/String;)I", path) end,
    }
end

--- Pure: the lines of Android's answer.
function Modules.parse(text)
    local out = {}
    for line in (text or ""):gmatch("[^\n]+") do
        local state, id, version, title, detail, key = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
        if state then out[#out + 1] = { state = state, id = id, version = version, title = title, detail = detail, key = key } end
    end
    return out
end

--- Pure: { [main.lua of a program] = error } -> "file<tab>reason" for that file and each file that the error names.
function Modules.failures(failed)
    local out, seen = {}, {}
    local function add(path, why)
        path = path:gsub("^%./", "")
        if not seen[path] then
            seen[path] = true
            out[#out + 1] = path .. "\t" .. why
        end
    end
    local mains = {}
    for main in pairs(failed or {}) do mains[#mains + 1] = main end
    table.sort(mains)
    for _, main in ipairs(mains) do
        local why = tostring(failed[main]):gsub("[%c]+", " ")
        add(main, why)
        for path in why:gmatch("([%w_%-%./]+%.lua):%d+:") do add(path, why) end
    end
    return table.concat(out, "\n")
end

--- Pure: what is to do, the most important first: { missing = {file, …}, bad = n, new = n, base = item or nil }.
function Modules.summary(list)
    local s, seen = { missing = {}, bad = 0, new = 0 }, {}
    for _, m in ipairs(list) do
        if m.state == "missing" then
            for file in m.detail:gmatch("[^,]+") do
                file = file:match("^%s*(.-)%s*$")
                if file ~= "" and not seen[file] then
                    seen[file] = true
                    s.missing[#s.missing + 1] = file
                end
            end
        elseif m.state == "bad" then s.bad = s.bad + 1
        elseif m.state == "new" then s.new = s.new + 1
        elseif m.state == "newbase" then s.base = m end
    end
    return s
end

function Modules.list() return Modules.parse(device().list()) end
function Modules.forgive() device().forgive() end
function Modules.folder() return device().folder() end
--- Android installs or updates this APK, and asks the user only when it must. False in a UniOS from before 93.
function Modules.install(path) return device().install(path) == 1 end

--- UniOS runs: its modules of this start are good, except the ones whose program did not load. True when there was one.
function Modules.running()
    local loader = package.loaded["pluginloader"]
    return device().running(Modules.failures(loader and loader.failed)) == 1
end

local since, troubles, count -- of this start
function Modules.trouble(text)
    if not since or os.time() - since > TRIAL then return end
    troubles = (troubles and troubles .. " " or "") .. tostring(text)
    count = count + 1
    if count < TROUBLES then return end
    since = nil
    -- the modules whose files the errors name are left out from the next start on
    return device().running(Modules.failures({ drawing = troubles })) == 1
end

function Modules.watch()
    since, troubles, count = os.time(), nil, 0
    local UIManager = require("ui/uimanager")
    local told
    local function tell()
        if told then return end
        told = true
        local ok, bad = pcall(Modules.running)
        if not ok then require("logger").warn("modules:", bad) return end
        return bad
    end
    UIManager:scheduleIn(WAIT, function()
        if tell() then
            local _ = require("gettext")
            UIManager:show(require("ui/widget/infomessage"):new{
                text = _("A new module did not work. From the next start on, UniOS uses the version before it. The program Modules says why."),
            })
        end
    end)
    -- closing UniOS oneself is no failed start
    local quit = UIManager.quit
    UIManager.quit = function(...)
        tell()
        return quit(...)
    end
end

return Modules
