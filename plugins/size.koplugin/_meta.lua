-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "kosSize",
    fullname = _("Size"),
    description = _([[Two controls for the whole system: zoom, how many pixels one quantum is, and padding, how much of it lies around every part. A smaller zoom puts more rows on a page.]]),
    app = { icon = "appbar.settings", order = 10 },
}
