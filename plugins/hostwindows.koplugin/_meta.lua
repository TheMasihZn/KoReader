-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "hostwindows",
    fullname = _("Windows elsewhere"),
    description = _([[UniOS's windows on the screen of a computer, each one a window of that system, or this whole screen as one monitor. The programs keep running here.]]),
    app = { icon = "appbar.search", order = 35, no_pair = true },
}
