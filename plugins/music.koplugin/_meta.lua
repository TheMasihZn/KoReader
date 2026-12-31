-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "music",
    fullname = _("Music"),
    description = _([[Reads music written in the system's language, shows it, plays it, and translates MIDI files into it.]]),
    app = { icon = "appbar.typeset", order = 32 },
}
