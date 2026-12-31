-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "whatsbuilt",
    fullname = _("What we built"),
    description = _([[Every action our apps and plugins added, with the gestures that run it and a tap to run it now, plus the things that work by themselves (keyboard dock, corner long-press to ALM, settings saved in Q). Nothing we build stays invisible.]]),
    app = { icon = "appbar.menu", order = 3 },
}
