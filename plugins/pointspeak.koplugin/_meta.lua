-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "pointspeak",
    fullname = _("Point and speak"),
    description = _([[Point, say "from here", point again, say "up to here": the text in between is selected, and what you say next is a comment on it. Teach your own sentences by saying them three times. A reader can follow the screen with a pointer of its own and press what you name, after you confirm.]]),
    app = { icon = "appbar.pokeball", order = 11 },
}
