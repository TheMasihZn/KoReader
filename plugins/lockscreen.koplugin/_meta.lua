-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "lockscreen",
    fullname = _("Lock screen"),
    description = _([[Your own lock screen, down to the pixel: time, charge, notifications, widgets, live pages, pictures and drawings. On the phone you make it; on a Kindle and other paper screens it stays on the panel while the device sleeps.]]),
    app = { icon = "appbar.settings", order = 36, no_pair = true },
}
