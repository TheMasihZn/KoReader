-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Book of UniOS"),
    description = _([[Everything that was said, everything that happened and every source file, in order. The system is made from it. What happened on this device has a page of its own.]]),
    app = {
        icon = "icon.svg",
        order = 3,
    },
}
