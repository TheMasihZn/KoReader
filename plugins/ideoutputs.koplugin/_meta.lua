-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("IntelliJ builds"),
    description = _([[What IntelliJ builds shows up here: Android apps to install, KOReader plugins to install, Lua scripts to run, jars to open in IntelliJ (APKintellij), and build reports. Looks in Q/builds (synced from every device), APKintellij and Download.]]),
    app = {
        icon = "appbar.tools",
        order = 25,
    },
}
