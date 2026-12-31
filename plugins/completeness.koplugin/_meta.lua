-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "completeness",
    fullname = _("Is UniOS complete?"),
    description = _([[Opens every program made so far, one after the other, and says which work. Afterwards it does the same with the pages, screens and big files of the APK.]]),
    app = { icon = "appbar.menu", order = 3 },
}
