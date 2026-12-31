-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Task manager"),
    description = _([[Every model and every program that runs in UniOS: how much of the phone's processing and memory it uses, and how much processing it may use at most. A limit stays until you change it, also for a model that is not running yet.]]),
    app = {
        icon = "appbar.typeset",
        order = 7,
    },
}
