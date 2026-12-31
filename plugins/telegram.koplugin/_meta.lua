-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Telegram"),
    description = _([[Your own Telegram bots as a way into UniOS: a bot can be the phone's clipboard, or take sentences and commands. A bot obeys only your Telegram account. Steps that can't be undone ask you first.]]),
    app = { icon = "appbar.tools", order = 8 },
}
