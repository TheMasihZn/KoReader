-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Energy"),
    description = _([[Where the energy of a charger goes: into the battery, into work, and as heat into the room and outside, in joules and euros. Chargers that only wait are counted too, and on a phone the battery is measured.]]),
    app = {
        icon = "lightning",
        order = 34,
    },
}
