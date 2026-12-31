-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "kosThemes",
    fullname = _("Themes"),
    description = _([[A theme is a list of colours: background, primary, secondary, tertiary. Choose one, change any colour with the colour picker, or add your own theme. The whole system follows at once.]]),
    app = { icon = "appbar.settings", order = 10 },
}
