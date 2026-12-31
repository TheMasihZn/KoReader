-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "alm",
    fullname = _("ALM"),
    description = _([[Ask ALM from the menu, from gestures and from the terminal emulator. A language model answers (the one inside the APK or any OpenAI-compatible server); without one, or with an empty question, one of the 302 answers of the first ALM does.]]),
}
