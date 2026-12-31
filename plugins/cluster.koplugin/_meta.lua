-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Cluster"),
    description = _([[All your devices as one computer: what each can do right now, and your own Lua programs, spread over all of them.]]),
    app = {
        icon = "appbar.typeset",
        order = 7,
    },
}
