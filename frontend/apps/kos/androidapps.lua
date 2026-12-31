-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Other apps of the phone, straight through Android: open one, tell one something. For apps of UniOS that are APKs of their own
(UniOS Sandbox, UniOS Connect) and for "open <app>" by voice. Names are ASCII, as package names are.
]]
local M = {}
if jit then jit.off(true, true) end -- LuaJIT's compiler and Java calls do not go together (see android.lua)

local FLAG_NEW_TASK, FLAG_INCLUDE_STOPPED = 0x10000000, 0x20

--- Runs fn(call, str, activity) with JNI at hand; false outside Android, when Java throws, or when fn returns nothing.
local function java(fn)
    local ok, a = pcall(require, "android")
    if not (ok and type(a) == "table" and a.app and a.app.activity and a.jni) then return false end
    return a.jni:context(a.app.activity.vm, function(jni)
        local env, activity = jni.env, a.app.activity.clazz
        local e = env[0]
        local function threw()
            if e.ExceptionCheck(env) == 0 then return false end
            e.ExceptionClear(env)
            return true
        end
        if e.PushLocalFrame(env, 32) ~= 0 then threw() return false end -- its pop takes all references away
        -- An exception must be cleared before the next call, so each call looks at once.
        local function call(object, name, signature, ...)
            local method = e.GetMethodID(env, e.GetObjectClass(env, object), name, signature)
            if threw() or method == nil then return nil end
            local result
            if signature:sub(-1) == "V" then e.CallVoidMethod(env, object, method, ...) result = true
            elseif signature:sub(-2) == ")I" then result = tonumber(e.CallIntMethod(env, object, method, ...))
            else result = e.CallObjectMethod(env, object, method, ...) end
            if threw() or result == nil then return nil end
            return result
        end
        local function str(s) return e.NewStringUTF(env, s) end
        local function new(class, argument)
            local c = e.FindClass(env, class)
            if threw() then return nil end
            local o = e.NewObject(env, c, e.GetMethodID(env, c, "<init>", "(Ljava/lang/String;)V"), str(argument))
            return not threw() and o or nil
        end
        local done = fn(call, str, activity, new) and true or false
        e.PopLocalFrame(env, nil)
        return done
    end) and true or false
end

local function flags(call, intent, n)
    return call(intent, "addFlags", "(I)Landroid/content/Intent;", require("ffi").cast("int32_t", n))
end

local function launchIntent(call, str, activity, package)
    local manager = call(activity, "getPackageManager", "()Landroid/content/pm/PackageManager;")
    return manager and call(manager, "getLaunchIntentForPackage", "(Ljava/lang/String;)Landroid/content/Intent;", str(package))
end

--- Is the app on the phone, with something to open?
function M.there(package)
    return java(function(call, str, activity) return launchIntent(call, str, activity, package) end)
end

--- Opens the app; false when it is not there.
function M.open(package)
    return java(function(call, str, activity)
        local intent = launchIntent(call, str, activity, package)
        return intent and flags(call, intent, FLAG_NEW_TASK)
            and call(activity, "startActivity", "(Landroid/content/Intent;)V", intent)
    end)
end

--- Sends the app a message with a text extra "yes" for each name in `extras`; it arrives also when the app has never run.
function M.tell(package, action, extras)
    return java(function(call, str, activity, new)
        local intent = new("android/content/Intent", action)
        if not intent then return end
        call(intent, "setPackage", "(Ljava/lang/String;)Landroid/content/Intent;", str(package))
        flags(call, intent, FLAG_INCLUDE_STOPPED)
        for _, name in ipairs(extras or {}) do
            call(intent, "putExtra", "(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;", str(name), str("yes"))
        end
        return call(activity, "sendBroadcast", "(Landroid/content/Intent;)V", intent)
    end)
end

--- Starts whatever answers an intent: its action, and texts to go with it.
function M.start(action, extras)
    return java(function(call, str, activity, new)
        local intent = new("android/content/Intent", action)
        if not intent then return end
        for name, text in pairs(extras or {}) do
            call(intent, "putExtra", "(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;", str(name), str((text:gsub("[\240-\247][\128-\191]*", "")))) -- Java wants characters beyond 16 bits written in another way
        end
        return flags(call, intent, FLAG_NEW_TASK) and call(activity, "startActivity", "(Landroid/content/Intent;)V", intent)
    end)
end

--- How loud music and films are: now, at most; nil when Android does not say. With `to` it is set first.
function M.volume(to)
    local now, most
    java(function(call, str, activity)
        local audio, int = call(activity, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;", str("audio")), require("ffi").typeof("int32_t")
        if not audio then return end
        local MUSIC = int(3)
        if to then call(audio, "setStreamVolume", "(III)V", MUSIC, int(to), int(0)) end
        most, now = call(audio, "getStreamMaxVolume", "(I)I", MUSIC), call(audio, "getStreamVolume", "(I)I", MUSIC)
        return true
    end)
    if now and most and most > 0 then return now, most end
end

return M
