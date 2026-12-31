-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Master record"),
    description = _([[Every file that a program of UniOS makes, changes, moves or deletes, with the program and the time. Here you also say which program may write where, and when the record goes from memory to permanent storage.]]),
    app = {
        icon = "appbar.filebrowser",
        order = 6,
    },
}
