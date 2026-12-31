-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Live state"),
    description = _([[Watch what you say become one state. Every sentence is added to an append-only stream; "go back three words and replace it with…" changes the state without changing the stream. See the state as an arrow on the unit sphere, its words as codes, and its 51 numbers. Step back and forth, undo, or take a snapshot.]]),
    app = { icon = "appbar.navigation", order = 7 },
}
