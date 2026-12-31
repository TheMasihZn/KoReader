-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Keyboard layout optimizer"),
    description = _([[Rearranges the letter keys of QWERTY to minimize finger travel time for your own texts, and puts the result into KOReader's own on-screen keyboard ("qk" on the globe key). Results are saved in the Q tree, so every device sees them; layouts made in the Q app can be used the same way.]]),
    app = {
        icon = "appbar.typeset",
        order = 28,
    },
}
