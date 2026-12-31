-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "kosPhase",
    fullname = _("Phase"),
    description = _([[Where the records of UniOS sit between t₀, the first record, and t₋₀, now (the record that has not happened yet). Records count forward t₀, t₁, … and back t₋₁, t₋₂, …, as in programming. Also turns a simulation's zoom into a decade and a phase.]]),
    app = { icon = "appbar.navigation", order = 8 },
}
