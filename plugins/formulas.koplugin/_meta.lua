-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "formulas",
    fullname = _("Formulas"),
    description = _([[Compile and evaluate .formulas files from the master plan. Each input is a live control; tapping any output drills into its subsystem (self-similar zoom). Preserves [KNOWN PHYSICS], [MASIH HYPOTHESIS] and [GUESS] labels honestly.]]),
    app = { icon = "appbar.typeset", order = 10 },
}
