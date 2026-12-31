-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "snapshot",
    fullname = _("Snapshots"),
    description = _([[Save where an unfinished discussion stands as one plain Markdown file: decisions, open questions, the next step and the formulas in play. Each one is numbered 0000, 0001, … (after 9999 comes 9999 0000) and states the time, this device and the devices connected to it. Open it later here, or hand it to an assistant to continue from the same point.]]),
    app = {
        icon = "appbar.typeset",
        order = 37,
    },
}
