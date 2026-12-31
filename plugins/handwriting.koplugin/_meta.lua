-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "handwriting",
    fullname = _("Handwriting"),
    description = _([[The font of UniOS in your own hand. One character after another stands before you, you write it, and from then on every text of UniOS is written with it. What you don't write stays as it is. Persian letters are written without dots: the dots and most of the joined forms are made from what you wrote.]]),
    app = { icon = "appbar.textsize", order = 11 },
}
