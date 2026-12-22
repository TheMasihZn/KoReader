local _ = require("gettext")
return {
    fullname = _("QUI"),
    description = _([[Commands for the desktop: open a corridor's panel by its id, add or take out its content, take snapshots, go back, and share the state with your other devices through Q. Only changes are saved, so every step can be undone.]]),
    app = { icon = "appbar.tools", order = 36 },
}
