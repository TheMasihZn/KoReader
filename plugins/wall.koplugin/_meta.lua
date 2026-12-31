-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "wall",
    fullname = _("Endless table"),
    description = _([[All programs on a table without an end that you move under your hand. Each open one is a sheet, live, beside the others.]]),
    app = { icon = "column.two", order = 10, no_pair = true, window = { minWidth = 320, minHeight = 480 } },
}
