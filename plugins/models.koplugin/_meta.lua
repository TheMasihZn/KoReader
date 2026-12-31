-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "models",
    fullname = _("Models"),
    description = _([[Finds models on Hugging Face, brings them to the phone, and makes each one an ability of the whole system: on selected text in every app, and as a microphone without noise.]]),
    app = { icon = "appbar.search", order = 34, no_pair = true },
}
