-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "kosReminders",
    fullname = _("Reminders"),
    description = _([[Reminders that fire when something happens, not at a clock time: when you come back to the device, plug or unplug the charger, go online, open a book or an app, or after every N page turns.]]),
    app = { icon = "appbar.settings", order = 11 },
}
