-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Plays a sound file inside UniOS (no other program opens).

    Sound.play(path, from_ms)   -- true when the device plays it; false where there is no player (desktop)
    Sound.stop()

Android: MainActivity.playSound / stopSound (voice/SoundPlayer.kt). An older launcher without them: silent, no error.
]]
local Sound = {}

--- Replaceable for tests: { play = fn(path, from_ms) -> bool, stop = fn() }
Sound._device = nil

local function call(method, sig, use)
    local ok, android = pcall(require, "android")
    if not (ok and android and android.app and android.app.activity and android.jni) then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env, me = jni.env, android.app.activity.clazz
        local class = env[0].GetObjectClass(env, me)
        local id = env[0].GetMethodID(env, class, method, sig)
        env[0].DeleteLocalRef(env, class)
        if id == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        return use(env, me, id)
    end)
end

function Sound.play(path, from_ms)
    if Sound._device then return Sound._device.play(path, from_ms or 0) end
    return call("playSound", "(Ljava/lang/String;I)I", function(env, me, id)
        local text = env[0].NewStringUTF(env, path)
        -- a bare Lua number would be passed as a double here
        local r = env[0].CallIntMethod(env, me, id, text, require("ffi").new("int32_t", from_ms or 0))
        env[0].DeleteLocalRef(env, text)
        return tonumber(r) == 1
    end) or false
end

function Sound.stop()
    if Sound._device then return Sound._device.stop() end
    call("stopSound", "()V", function(env, me, id) env[0].CallVoidMethod(env, me, id) end)
end

return Sound
