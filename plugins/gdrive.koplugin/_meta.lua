-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Google Drive (Q)"),
    description = _([[Sidebar-free Google Drive & Q workspace with show-path breadcrumb bar, Get answers from Drive / Ask Gemini, Suggest file moves, filter chips, and async rclone Google Drive sync.]]),
    app = {
        icon = "appbar.filebrowser",
        order = 8,
    },
}
