-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "kosAlphabet",
    fullname = _("Alphabet"),
    description = _([[Your own alphabet (magic charset): every shape you draw in one stroke is one character. Enrol a character by drawing it three times, like a signature lock, then say what it means: a letter, a word, an operator (op:join) or a command for the computer (cmd:open gemma). Characters can be put through operations (reverse, mirror, turn, join, blend) and the result is a character again, so rows of characters are programs whose output is a row of characters.]]),
    app = { icon = "appbar.textsize", order = 10 },
}
