-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Diode rectifier"),
    description = _([[A half-wave rectifier with a smoothing capacitor: voltages and diode current over time. Translated from a MATLAB program.]]),
    app = {
        icon = "appbar.typeset",
        order = 31,
    },
}
