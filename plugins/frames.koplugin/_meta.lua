-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "kosFrames",
    fullname = _("Frames"),
    description = _([[Type raw values now, give them labels later (lazy evaluation). Repeated values are grouped and summed (10, 10, 10 → 30), a sum near zero counts as zero, and the stutter count shows how many steps repeat the one before. Saved as one append-only .record file.]]),
    app = { icon = "appbar.textsize", order = 12 },
}
