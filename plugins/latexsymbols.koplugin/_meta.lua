-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("LaTeX symbols"),
    description = _([[Turns LaTeX commands such as \alpha, \leq or \resistance into Unicode symbols, for typed text, selected text in a book, or whole .tex files saved to Q/latex. For whole formatted .tex pages, use LaTeX view.]]),
    app = {
        icon = "appbar.textsize",
        order = 26,
    },
}
