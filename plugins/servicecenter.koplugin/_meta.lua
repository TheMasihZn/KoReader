-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Service Center"),
    description = _([[One-tap hub for reusable Google Colab background jobs, Google Services & Actions, local LLM/Gemma code workflows, one-liners, and adaptive ping-pong reply-timeout scheduling.]]),
    app = {
        icon = "appbar.tools",
        order = 11,
    },
}
