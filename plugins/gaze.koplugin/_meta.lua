-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "gaze",
    fullname = _("Gaze"),
    description = _([[Shows where your eyes look, with the front camera: around the place you look at everything stays clear, and a soft ring surrounds it. Each eye has its own ring; where both agree they become one. Nothing leaves the phone.]]),
    app = { icon = "appbar.search", order = 35, no_pair = true },
}
