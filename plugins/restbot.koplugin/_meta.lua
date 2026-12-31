-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "kosRestBot",
    fullname = _("REST"),
    description = _([[HTTP requests become REST calls on this device: GET and SET settings, open apps, send events, add routes on the fly. New routes wait for your approval here. Only the tokens you list are answered.]]),
    app = { icon = "appbar.tools", order = 8 },
}
