-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Spoken replies for every app (`apps/kos/speech.lua`), at one speed that is always in force.

    local Speech = require("apps/kos/speech")
    Speech.say("Done. Three new messages.")   -- Android TextToSpeech, at Speech.rate()
    Speech.setRate(1.5)                        -- 0.5x .. 3x, live: the next sentence already uses it

The speed is kept by the Android side (voice/Speaker.kt, preference voice_tts_rate) so the Quick settings slider
(tile "Voice speed"), the Slower/Faster buttons of the voice notification and every reply share one value; the
setting `voice_tts_rate` mirrors it for the desktop and for tiles. While a reply is spoken the assistant face
(apps/kos/azarnava.lua) shows "speaking".
]]

local Speech = {
    KEY = "voice_tts_rate",
    MIN = 0.5,
    MAX = 3.0,
    STEP = 0.05,
    WORDS_PER_SECOND = 2.6, -- at 1x, to time the "speaking" face
}

--- Replaceable for tests: { speak = fn(text) -> bool, rate = fn() -> number|nil, setRate = fn(r) -> number|nil, stop = fn() }
Speech._device = nil

function Speech.clamp(r)
    r = tonumber(r) or 1
    if r < Speech.MIN then r = Speech.MIN elseif r > Speech.MAX then r = Speech.MAX end
    return math.floor(r / Speech.STEP + 0.5) * Speech.STEP
end

--- 0..1 along the slider -> rate, and back.
function Speech.fromFraction(f)
    f = math.max(0, math.min(1, tonumber(f) or 0))
    return Speech.clamp(Speech.MIN + f * (Speech.MAX - Speech.MIN))
end

function Speech.toFraction(r)
    return (Speech.clamp(r) - Speech.MIN) / (Speech.MAX - Speech.MIN)
end

--- "1.5×"
function Speech.label(r)
    local s = string.format("%.2f", Speech.clamp(r)):gsub("0+$", ""):gsub("%.$", "")
    return s .. "×"
end

-- JNI ------------------------------------------------------------------------------------------------

local function jniCall(method, sig, kind, arg)
    local ok_a, android = pcall(require, "android")
    if not (ok_a and android and android.app and android.app.activity and android.jni) then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env = jni.env
        local cls = env[0].GetObjectClass(env, android.app.activity.clazz)
        local mid = env[0].GetMethodID(env, cls, method, sig)
        env[0].DeleteLocalRef(env, cls)
        if mid == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        if kind == "int_str" then
            local s = env[0].NewStringUTF(env, arg)
            local r = env[0].CallIntMethod(env, android.app.activity.clazz, mid, s)
            env[0].DeleteLocalRef(env, s)
            return tonumber(r)
        elseif kind == "int_int" then
            return tonumber(env[0].CallIntMethod(env, android.app.activity.clazz, mid, require("ffi").new("int32_t", arg))) -- a bare number would go as a double
        elseif kind == "int" then
            return tonumber(env[0].CallIntMethod(env, android.app.activity.clazz, mid))
        else
            env[0].CallVoidMethod(env, android.app.activity.clazz, mid)
            return true
        end
    end)
end

local function device()
    if Speech._device then return Speech._device end
    return {
        speak = function(text) return jniCall("speakText", "(Ljava/lang/String;)I", "int_str", text) == 1 end,
        rate = function()
            local p = jniCall("ttsRatePercent", "()I", "int")
            return p and p / 100 or nil
        end,
        setRate = function(r)
            local p = jniCall("setTtsRatePercent", "(I)I", "int_int", math.floor(r * 100 + 0.5))
            return p and p / 100 or nil
        end,
        stop = function() return jniCall("stopSpeaking", "()V", "void") end,
    }
end

local function settings() return rawget(_G, "G_reader_settings") end

-- API ------------------------------------------------------------------------------------------------

--- The reply speed (the device's when there is one, else the setting, else 1).
function Speech.rate()
    local r = device().rate()
    if r then
        local s = settings()
        if s and s:readSetting(Speech.KEY) ~= r then s:saveSetting(Speech.KEY, r) end
        return Speech.clamp(r)
    end
    local s = settings()
    return Speech.clamp(s and s:readSetting(Speech.KEY) or 1)
end

--- Sets the speed (clamped, 0.05 steps); applies at once. Returns the value in force.
function Speech.setRate(r)
    r = Speech.clamp(r)
    local applied = device().setRate(r)
    local s = settings()
    if s then s:saveSetting(Speech.KEY, applied or r) end
    return applied or r
end

--- Seconds a text takes at the current speed (rough, for the face's "speaking" state).
function Speech.duration(text, rate)
    local words = 0
    for _w in tostring(text or ""):gmatch("%S+") do words = words + 1 end
    return words / (Speech.WORDS_PER_SECOND * (rate or Speech.rate()))
end

--- Says `text` (queued after what is being said). Returns true if handed to a speech engine.
function Speech.say(text)
    if type(text) ~= "string" or not text:find("%S") then return false end
    local ok = device().speak(text)
    if ok then
        pcall(function() require("apps/kos/azarnava").speakingFor(Speech.duration(text)) end)
    end
    return ok and true or false
end

function Speech.stop()
    device().stop()
    pcall(function() require("apps/kos/azarnava").setState("idle") end)
end

return Speech
