-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "errorinbox",
    fullname = _("Error inbox"),
    description = _([[Collects every error in one place (Q/errors/inbox.jsonl): errors caught while you tap, KOReader's crash.log, and anything you share to Q/errors/shared. "Give me the errors" copies ONE prompt with all of them for an LLM.]]),
    app = { icon = "kos.qs.plugin", order = 12 },
}
