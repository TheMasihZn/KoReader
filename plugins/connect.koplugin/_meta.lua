-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "connect",
    fullname = _("UniOS Connect"),
    description = _([[Other phones and computers: files, clipboard, notifications, touchpad and media of all of them, commands that run on them, and every change of their screen, one after the other, in a file that only grows. Each device decides for itself what it allows.]]),
    app = { icon = "appbar.search", order = 36, no_pair = true },
}
