-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Docs"),
    description = _([[Every part of UniOS on a page of its own, with its source code. A long press on any menu, button or program opens its page; any .md file opens here.]]),
    app = {
        icon = "appbar.textsize",
        order = 3,
    },
}
