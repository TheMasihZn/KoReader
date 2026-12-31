-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "thumbinput",
    fullname = _("Thumb input"),
    description = _([[Draw once around the place your thumb reaches without effort. In that area you draw characters of your own for letters, commands and any action; resting there turns it into a pointing stick, a tap on the back of the phone clicks, and around it lie functions such as back, home, volume and brightness.]]),
    app = { icon = "appbar.pokeball", order = 11 },
}
