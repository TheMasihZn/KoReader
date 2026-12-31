-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "voicenotes",
    fullname = _("Voice notes"),
    description = _([[Voice messages like Telegram's: hold the microphone and speak, let go to keep it. Slide left to throw it away, slide up to keep recording without holding. Each note shows its waveform, its length and what was said in it.]]),
    app = { icon = "kos.app.record", order = 13 },
}
