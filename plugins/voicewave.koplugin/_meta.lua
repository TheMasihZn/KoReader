-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "voicewave",
    fullname = _("Voice wave"),
    description = _([[Keeps the microphone open and shows a Gemini Live style voice animation in its own strip along the bottom of the screen while you talk. Only loudness is measured: nothing is recorded or sent.]]),
    app = { icon = "appbar.settings", order = 12 },
}
