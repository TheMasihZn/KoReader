-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("QUI"),
    description = _([[Commands for the desktop: open a program's panel by its id, add or take out its content, take snapshots, go back, and share the state with your other devices through Q. Only changes are saved, so every step can be undone.]]),
    app = { icon = "appbar.tools", order = 36 },
}
