-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("N bodies"),
    description = _([[Three bodies, or up to twelve, that pull each other by gravity. No formula knows their path, so it is walked step by step: the figure of eight, Lagrange's triangle, Burrau's 3-4-5, the inner planets, or a cloud.]]),
    app = {
        icon = "appbar.typeset",
        order = 31,
    },
}
