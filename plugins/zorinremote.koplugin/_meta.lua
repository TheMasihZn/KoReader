-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Zorin Touch Remote"),
    description = _([[View your Zorin OS / Linux / Windows computer screen live inside UniOS and control it with direct touch, drag, scroll, and keyboard transfer.]]),
    app = {
        icon = "appbar.navigation",
        order = 12,
    },
}
