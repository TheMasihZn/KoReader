-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    fullname = _("Colab AI"),
    description = _([[On-demand Google Colab AI chats directly from the main search bar (colab.research.google.com), append-only Q/colab/chat-log.jsonl history, and embedded 127.0.0.1 HTTP micro-app server for Q/microapps/.]]),
    app = {
        icon = "kos.chat",
        order = 12,
    },
}
