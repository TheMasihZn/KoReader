-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "djai",
    fullname = _("DJAI"),
    description = _([[Takes a song apart into vocals, drums, bass, guitar, piano and the rest, shows them, and plays the ones you want, so you can play along.]]),
    app = { icon = "appbar.typeset", order = 33, no_pair = true },
}
