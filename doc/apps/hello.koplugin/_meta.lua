-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Hello"),
    description = _([[A template app for UniOS. Copy this folder and rename it.]]),
    -- This table is what turns a plugin into an app on the home screen.
    app = {
        icon = "appbar.typeset", -- a KOReader icon name, or a file in this folder, e.g. "icon.svg"
    },
}
