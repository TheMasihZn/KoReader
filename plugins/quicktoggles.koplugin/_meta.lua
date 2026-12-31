-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local _ = require("gettext")
return {
    name = "quicktoggles",
    fullname = _("Quick settings"),
    description = _([[Android quick-settings tiles for KOReader and kos features: Wi-Fi, night mode, light, rotation lock, Back button, keyboard dock, Q sync, text and interface size, plugins and more. Tap a tile to switch it, hold it for its full settings, Edit to reorder, hide or add tiles.]]),
    app = { icon = "kos.quicktiles", order = 11 },
}
