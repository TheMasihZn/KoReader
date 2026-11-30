local _ = require("gettext")
return {
    name = "kosPhase",
    fullname = _("Phase"),
    description = _([[Where the fork stands on one cycle, t₀ to t₋₀, as a single number. Every version in the change log is a frame; the cycle ends at the target version (1.0.0 unless you set another). Also turns a simulation's zoom into a decade and a phase.]]),
    app = { icon = "appbar.navigation", order = 8 },
}
