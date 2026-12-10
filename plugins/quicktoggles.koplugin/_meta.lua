local _ = require("gettext")
return {
    name = "quicktoggles",
    fullname = _("Quick Toggles"),
    description = _([[Android notification-shade style visual tile toggles for KOReader & KOReader OS features: Wi-Fi, Night mode, Keyboard dock, Pop-up scaling, Live LaTeX preview, QK layout, Titlebar, Nav bar, and more.]]),
    app = { icon = "appbar.settings", order = 11 },
}
