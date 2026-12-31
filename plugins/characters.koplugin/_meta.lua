-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Characters"),
    description = _([[All characters there are, with the symbols of Holy Cart: find them by a word in Persian, English or Italian, copy them into any text, or draw on from them. Hold any icon of UniOS to use one as its icon.]]),
    app = {
        icon = "appbar.typeset",
        order = 36,
    },
}
