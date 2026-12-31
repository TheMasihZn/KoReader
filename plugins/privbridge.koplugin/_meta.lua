-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "privbridge",
    fullname = _("Shell bridge"),
    description = _([[On-device Android Wireless Debugging pairing and persistent uid-2000 shell bridge (:privbridge). Self-grants WRITE_SECURE_SETTINGS and runs shell-level commands from UniOS Lua.]]),
    app = { icon = "kos.qs.plugin", order = 13 },
}
