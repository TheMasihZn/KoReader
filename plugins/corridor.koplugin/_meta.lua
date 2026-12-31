-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "corridor",
    fullname = _("Corridor"),
    description = _([[A UniOS of its own inside a window: its own Home, taskbar and windows, with your settings.]]),
    app = { icon = "column.two", order = 11, no_pair = true, window = { minWidth = 320, minHeight = 480 } },
}
