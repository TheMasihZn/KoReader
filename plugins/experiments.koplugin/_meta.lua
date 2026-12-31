-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "kosExperiments",
    fullname = _("Experiments"),
    description = _([[Physical experiments you can run at home, with a control for every input and the results recalculated live. First one: the volume and density of an object with Archimedes' principle, three ways (overflow, hanging scale, kitchen scale). Each run is logged in experiments/archimedes.record.csv.]]),
    app = { icon = "appbar.pageview", order = 13 },
}
