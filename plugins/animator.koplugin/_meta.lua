-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Animator"),
    description = _([[Write a text and the line around its letters burns: noise that spreads as heat, by Fourier's equation, frame by frame; only the changes are kept. Letters are chosen in groups or with a lasso, and stretched. The boot animation of UniOS is made with it.]]),
    app = { icon = "appbar.typeset", order = 32 },
}
