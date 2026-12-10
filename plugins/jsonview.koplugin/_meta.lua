local _ = require("gettext")
return {
    name = "jsonview",
    fullname = _("JSON viewer"),
    description = _([[View, pretty-print, sort, minify, search, and save .json, .jsonl, .ndjson, and .geojson files with exact syntax error reporting.]]),
    app = {
        icon = "appbar.textsize",
        order = 28,
    },
}
