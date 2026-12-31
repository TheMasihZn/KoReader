-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "sandbox",
    fullname = _("Sandbox"),
    description = _([[Apps of the phone in a space of their own: they see no other app and no file of yours, screenshots work, and what they look at is written down.]]),
    app = { icon = "appbar.tools", order = 35, no_pair = true },
}
