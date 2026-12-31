-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "qsettings",
    fullname = _("Settings in Q"),
    description = _([[Every setting you change is saved in Q and reaches every other Q: newest change wins, setting by setting. Device-only values (screen, window, Q id, caches) stay on this device.]]),
}
