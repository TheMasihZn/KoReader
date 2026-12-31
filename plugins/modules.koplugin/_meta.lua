-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Modules"),
    description = _([[UniOS is made of the files in the phone's folder UniOS. Shows every module and its version, which one is used, which was left out and why, and which file is still missing.]]),
    app = {
        icon = "appbar.typeset",
        order = 6,
    },
}
