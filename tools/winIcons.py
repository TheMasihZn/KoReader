#!/usr/bin/env python3
"""Makes the icons of the Windows look (apps/kos/winstyle.lua) from Microsoft's Fluent UI System Icons (MIT).

    npm pack @fluentui/svg-icons && tar xzf fluentui-svg-icons-*.tgz
    python3 tools/winIcons.py package/icons

Writes resources/icons/mdlight/kos.win.*.svg:
  kos.win.app.<app id>.svg   a coloured rounded tile with a white Fluent glyph, one per app
  kos.win.<glyph>.svg        plain glyphs for the taskbar, the Start menu and the title bar
"""
import os
import re
import sys

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "resources", "icons", "mdlight")

# app id: (Fluent glyph, tile colour top, tile colour bottom)
BLUE, TEAL, GREEN, ORANGE, RED, PURPLE, PINK, SLATE = (
    ("#2B88D8", "#0F5FB0"), ("#1FB5B5", "#0B7A83"), ("#3FB55A", "#1C7F3B"), ("#F59B23", "#D0670A"),
    ("#E8564A", "#B52A25"), ("#8A63D2", "#5B35A5"), ("#E05AA0", "#AE2F74"), ("#6B7785", "#424C58"))
APPS = {
    "continue": ("book_open", BLUE), "history": ("history", TEAL), "favorites": ("star", ORANGE),
    "collections": ("library", PURPLE), "search": ("search", SLATE), "dictionary": ("book_letter", RED),
    "wikipedia": ("globe", SLATE), "audio": ("speaker_2", PINK), "windows": ("window_multiple", BLUE),
    "settings": ("settings", SLATE), "focus": ("timer", GREEN), "gemma": ("chat_sparkle", BLUE),
    "canvas": ("draw_shape", PINK), "logcat": ("document_text", GREEN), "debugger": ("bug", RED),
    "share": ("share_android", TEAL), "phase": ("data_trending", PURPLE), "restbot": ("bot", TEAL),
    "entropy": ("scales", PURPLE), "alphabet": ("text_font", ORANGE), "formulas": ("math_formula", BLUE),
    "themes": ("paint_brush", PINK), "quicktoggles": ("options", BLUE), "reminders": ("alert", ORANGE),
    "servicecenter": ("server", SLATE), "terminal": ("code", ("#3A3F47", "#15181C")),
    "colabai": ("rocket", ORANGE), "errorinbox": ("error_circle", RED), "frames": ("document_multiple", TEAL),
    "voicewave": ("mic", PURPLE), "experiments": ("beaker", GREEN), "ideoutputs": ("branch_fork", RED),
    "studio": ("code_block", PURPLE), "latexsymbols": ("text_t", TEAL), "sheets": ("table_simple", GREEN),
    "latexview": ("eye", BLUE), "jsonview": ("braces", ORANGE), "keyboardlayout": ("keyboard", SLATE),
    "readingcomfort": ("lightbulb", ORANGE), "appinstaller": ("apps_add_in", BLUE), "pendulums": ("pulse", RED),
    "updates": ("arrow_sync", BLUE), "lightlab": ("flash", ORANGE), "icons": ("image_edit", PINK),
    "viewer3d": ("cube", TEAL), "snapshot": ("camera", SLATE), "versions": ("document_multiple", PURPLE),
    "texteditor": ("note", BLUE), "httpinspector": ("plug_connected", TEAL), "SSH": ("lock_closed", SLATE),
    "qrclipboard": ("qr_code", SLATE), "whatsbuilt": ("text_bullet_list_square", GREEN), "gdrive": ("cloud", BLUE),
    "assistant": ("mic_sparkle", BLUE), "zorinremote": ("desktop", TEAL), "voxelroom": ("cube", PURPLE),
    "privbridge": ("shield", RED),
}

# plain glyphs: our name: (Fluent file, colour)
INK = "#1B1B1B"
GLYPHS = {
    "start": ("apps_24_filled", "#005FB8"), "search": ("search_24_regular", INK), "wifi": ("wifi_1_24_regular", INK),
    "wifi_off": ("wifi_off_24_regular", INK), "power": ("power_24_regular", INK), "settings": ("settings_24_regular", INK),
    "left": ("chevron_left_24_regular", INK), "right": ("chevron_right_24_regular", INK),
    "user": ("person_circle_24_regular", INK), "tasks": ("square_multiple_24_regular", INK),
    "minimize": ("subtract_24_regular", INK), "maximize": ("maximize_24_regular", INK),
    "restore": ("square_multiple_24_regular", INK), "close": ("dismiss_24_regular", INK),
    "menu": ("panel_left_24_regular", INK),
}
for i in range(11):
    GLYPHS["battery%d" % i] = ("battery_%d_24_regular" % i, INK)


def paths(src, name):
    with open(os.path.join(src, name + ".svg"), encoding="utf-8") as f:
        found = re.findall(r'<path[^>]*\sd="([^"]+)"', f.read())
    if not found:
        raise SystemExit("no path in " + name)
    return found


def write(name, body):
    with open(os.path.join(OUT, "kos.win.%s.svg" % name), "w", encoding="utf-8", newline="\n") as f:
        f.write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48">%s</svg>\n' % body)


def shape(ds, fill, move):
    return '<g transform="%s" fill="%s">%s</g>' % (move, fill, "".join('<path d="%s"/>' % d for d in ds))


def main(src):
    for app, (glyph, (top, bottom)) in APPS.items():
        write("app." + app,
              '<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="%s"/>'
              '<stop offset="1" stop-color="%s"/></linearGradient></defs>'
              '<rect x="3" y="3" width="42" height="42" rx="9" fill="url(#g)"/>' % (top, bottom)
              + shape(paths(src, glyph + "_24_filled"), "#FFFFFF", "translate(10 10) scale(1.1667)"))
    # Files: a yellow folder of our own, no tile
    write("app.files", '<path d="M4 12a4 4 0 0 1 4-4h10l5 5h17a4 4 0 0 1 4 4v6H4z" fill="#D9930D"/>'
          '<path d="M4 20a3 3 0 0 1 3-3h34a3 3 0 0 1 3 3v17a4 4 0 0 1-4 4H8a4 4 0 0 1-4-4z" fill="#FFCA3A"/>'
          '<rect x="15" y="34" width="18" height="4" rx="2" fill="#1F7FD1"/>')
    for name, (glyph, colour) in GLYPHS.items():
        write(name, shape(paths(src, glyph), colour, "scale(2)"))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(sys.argv[1])
