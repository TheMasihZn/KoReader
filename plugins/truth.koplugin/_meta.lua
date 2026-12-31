-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "truth",
    fullname = _("Truth"),
    description = _([[One device, named حق, keeps the files of all your devices. Copies a phone to it over your own Wi-Fi, reads everything back, says what is still missing before you reset the phone, and brings the files back afterwards.]]),
    app = { icon = "appbar.filebrowser", order = 7 },
}
