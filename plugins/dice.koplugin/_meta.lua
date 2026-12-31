-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Dice"),
    description = _([[Rolls without an end: how far the last 2 to 30,000 are from pure chance, what that says about the next one, and whether that forecast is any better than always saying 1/6. Fair, loaded and sticky dice, or your own rolls.]]),
    app = {
        icon = "appbar.typeset",
        order = 32,
    },
}
