-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Studio"),
    description = _([[Write UniOS apps on the device: create an app from a template, edit its files, check them for errors, read the log, and package the app as a .zip to share.]]),
    app = {
        icon = "appbar.typeset",
        order = 25,
    },
}
