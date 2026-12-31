-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "laptop",
    fullname = _("UniOS on a laptop"),
    description = _([[Opens your programs and one folder of this phone in the browser of a laptop, over the network around you or over SSH. It is an app of its own, and nothing of it runs while it is closed.]]),
    app = { icon = "appbar.search", order = 35, no_pair = true },
}
