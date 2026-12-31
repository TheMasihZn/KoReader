-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What is said in a sound file (Ogg Opus as Telegram has it, MP3, M4A, WAV …). The work is the launcher's: voice/FileText.kt.

    VoiceFile.can()             -> true when this UniOS has it
    VoiceFile.write(path, done) -> done({ text, raw, lang, ms, model }) or done(nil, why); model: "persian" or "bundled"

The answer stays beside the sound file, as <path>.json, so nothing is written down twice. text "" means that nobody speaks.
]]
local VoiceFile = {
    LOOK_SECONDS = 1,
    LONGEST_SECONDS = 2 * 3600, -- an hour of speech with the large model on a slow phone
}

local function read(path)
    local f = io.open(path, "rb")
    if not f then return end
    local ok, t = pcall(require("json").decode, f:read("*a"))
    f:close()
    return ok and type(t) == "table" and t or nil
end

--- On the phone. Replaced by tests: { can = fn() -> bool, start = fn(path) -> 1 or 0 }
VoiceFile._device = {
    can = function() return require("apps/kos/voicecommands").jniString("voicePersianModel") ~= nil end,
    start = function(path) return require("apps/kos/voicecommands").jniString("voiceFileText", path) end,
}

function VoiceFile.can()
    local ok, can = pcall(VoiceFile._device.can)
    return ok and can or false
end

--- pure: what the launcher wrote -> the answer, or nil and why
function VoiceFile.answer(t)
    if type(t) ~= "table" then return nil, "nothing" end
    if type(t.error) == "string" then return nil, t.error .. (type(t.why) == "string" and ": " .. t.why or "") end
    if type(t.text) ~= "string" then return nil, "nothing" end
    return { text = t.text, raw = t.raw, lang = t.lang, ms = tonumber(t.ms), model = t.model }
end

function VoiceFile.write(path, done)
    local got = VoiceFile.answer(read(path .. ".json"))
    if got then return done(got) end
    os.remove(path .. ".json") -- an answer that says "did not work" is no answer to a new try
    local ok, started = pcall(VoiceFile._device.start, path)
    if not ok or started ~= 1 then return done(nil, "no speech model") end
    local UIManager = require("ui/uimanager")
    local till = os.time() + VoiceFile.LONGEST_SECONDS
    local function look()
        local t = read(path .. ".json")
        if t then return done(VoiceFile.answer(t)) end
        if os.time() > till then return done(nil, "took too long") end
        UIManager:scheduleIn(VoiceFile.LOOK_SECONDS, look)
    end
    UIManager:scheduleIn(VoiceFile.LOOK_SECONDS, look)
end

return VoiceFile
