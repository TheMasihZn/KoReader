#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Makes the icons of the Windows look (apps/kos/winstyle.lua) from Microsoft's Fluent UI System Icons (MIT).

    npm pack @fluentui/svg-icons && tar xzf fluentui-svg-icons-*.tgz
    python3 tools/winIcons.py package/icons

Writes resources/icons/mdlight/kos.win.*.svg:
  kos.win.app.<app id>.svg   a coloured rounded tile with a white Fluent glyph, one per app
  kos.win.<glyph>.svg        plain glyphs for the taskbar, the Start menu, the title bar and Files
  kos.win.file.<kind>.svg    coloured file types for the rows of Files
  kos.win.ui.<icon>.svg      stand-ins for KOReader's own icons of that name (used by ui/widget/iconwidget.lua)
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
    "share": ("share_android", TEAL), "phase": ("data_trending", PURPLE), "livestate": ("globe_arrow_forward", BLUE), "restbot": ("bot", TEAL),
    "entropy": ("scales", PURPLE), "alphabet": ("text_font", ORANGE), "handwriting": ("signature", BLUE), "formulas": ("math_formula", BLUE),
    "themes": ("paint_brush", PINK), "quicktoggles": ("options", BLUE), "reminders": ("alert", ORANGE),
    "servicecenter": ("server", SLATE), "terminal": ("code", ("#3A3F47", "#15181C")),
    "colabai": ("rocket", ORANGE), "errorinbox": ("error_circle", RED), "frames": ("document_multiple", TEAL),
    "voicewave": ("mic", PURPLE), "experiments": ("beaker", GREEN), "ideoutputs": ("branch_fork", RED),
    "studio": ("code_block", PURPLE), "latexsymbols": ("text_t", TEAL), "sheets": ("table_simple", GREEN),
    "latexview": ("eye", BLUE), "jsonview": ("braces", ORANGE), "keyboardlayout": ("keyboard", SLATE),
    "readingcomfort": ("lightbulb", ORANGE), "appinstaller": ("apps_add_in", BLUE), "pendulums": ("pulse", RED), "animator": ("fire", ORANGE), "bodies": ("planet", PURPLE), "dice": ("DICE", GREEN), "energy": ("battery_charge", GREEN), "characters": ("emoji", ORANGE), "music": ("music_note_2", PINK), "djai": ("guitar", ORANGE), "models": ("brain", PURPLE), "gaze": ("eye_tracking", BLUE), "lockscreen": ("phone_lock", SLATE), "modules": ("layer_diagonal", TEAL), "tasks": ("gauge", GREEN),
    "updates": ("arrow_sync", BLUE), "lightlab": ("flash", ORANGE), "icons": ("image_edit", PINK),
    "viewer3d": ("cube", TEAL), "snapshot": ("camera", SLATE), "versions": ("document_multiple", PURPLE),
    "texteditor": ("note", BLUE), "httpinspector": ("plug_connected", TEAL), "SSH": ("lock_closed", SLATE),
    "qrclipboard": ("qr_code", SLATE), "whatsbuilt": ("text_bullet_list_square", GREEN), "completeness": ("checkmark", GREEN), "gdrive": ("cloud", BLUE),
    "assistant": ("mic_sparkle", BLUE), "zorinremote": ("desktop", TEAL), "voxelroom": ("cube", PURPLE),
    "privbridge": ("shield", RED), "laptop": ("laptop", TEAL),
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
    "menu": ("panel_left_24_regular", INK), "tick": ("checkmark_24_filled", "#FFFFFF"),
    "float": ("picture_in_picture_enter_24_regular", INK), "split": ("layout_column_two_24_regular", INK),
    "dock": ("panel_right_24_regular", INK), "swap": ("arrow_swap_24_regular", INK), "rotate": ("arrow_rotate_clockwise_24_regular", INK),
    "opacity": ("transparency_square_24_regular", INK), "pair": ("star_add_24_regular", INK),
    "full": ("full_screen_maximize_24_regular", INK), "unfull": ("full_screen_minimize_24_regular", INK),
    "zoomin": ("zoom_in_24_regular", INK), "zoomout": ("zoom_out_24_regular", INK), "zoomfit": ("zoom_fit_24_regular", INK),
    "kbd.docked": ("keyboard_dock_20_regular", INK), "kbd.split": ("keyboard_layout_split_20_regular", INK),
    "kbd.floating": ("keyboard_layout_float_20_regular", INK),
}
for ours, theirs in {
    "back": "arrow_left", "forward": "arrow_right", "up": "arrow_up", "refresh": "arrow_clockwise", "new": "add",
    "paste": "clipboard_paste", "select": "multiselect_ltr", "sort": "arrow_sort", "view": "grid", "more": "more_horizontal",
    "home": "home", "star": "star", "storage": "storage", "history": "history", "phone": "phone",
    "share": "share",
    "sort_up": "chevron_up", "sort_down": "chevron_down",
}.items():
    GLYPHS[ours] = (theirs + "_24_regular", INK)
for i in range(11):
    GLYPHS["battery%d" % i] = ("battery_%d_24_regular" % i, INK)

# file types: kind: (Fluent glyph, colour)
FILES = {
    "book": ("book_open", "#6B4FBB"), "pdf": ("document_pdf", "#D13438"), "image": ("image", "#0F7B83"),
    "text": ("text_align_left", "#5B6673"), "code": ("code", "#0F5FB0"), "audio": ("music_note_2", "#C2397F"),
    "video": ("video", "#8A3FC0"), "archive": ("folder_zip", "#B26A00"), "other": ("document", "#7A8490"),
}

# KOReader's icon name: Fluent glyph
UI = {
    "home": "home", "plus": "add", "check": "checkmark", "close": "dismiss", "cancel": "dismiss", "edit": "edit",
    "chevron.left": "chevron_left", "chevron.right": "chevron_right", "chevron.up": "chevron_up", "back.top": "arrow_left",
    "back.top.rtl": "arrow_right", "move.up": "arrow_up", "move.down": "arrow_down", "info": "info",
    "appbar.search": "search", "appbar.settings": "settings", "appbar.tools": "wrench", "appbar.menu": "navigation",
    "appbar.filebrowser": "folder", "appbar.navigation": "compass_northwest", "appbar.typeset": "text_font",
}
NOTICES = {"notice-info": ("info_24_filled", "#005FB8"), "notice-question": ("question_circle_24_filled", "#005FB8"),
           "notice-warning": ("warning_24_filled", "#D98C00")}


def paths(src, name):
    if name.startswith("DICE_"):  # Fluent has none
        from bwIcons import OWN
        return [OWN["DICE"]]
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
    # the back button of the taskbar: a round one in the accent colour, by day and by night
    for name, top, bottom, ink in (("day", "#2A86DE", "#005FB8", "#FFFFFF"), ("night", "#8ADCFF", "#4FB9EA", "#000000")):
        write("back." + name,
              '<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="%s"/>'
              '<stop offset="1" stop-color="%s"/></linearGradient></defs>'
              '<circle cx="24" cy="24" r="23" fill="url(#g)"/>' % (top, bottom)
              + shape(paths(src, "arrow_left_24_filled"), ink, "translate(9.6 9.6) scale(1.2)"))
    write("file.folder", '<path d="M5 13a4 4 0 0 1 4-4h9l5 5h16a4 4 0 0 1 4 4v5H5z" fill="#D9930D"/>'
          '<path d="M5 21a3 3 0 0 1 3-3h32a3 3 0 0 1 3 3v15a4 4 0 0 1-4 4H9a4 4 0 0 1-4-4z" fill="#FFCA3A"/>')
    for kind, (glyph, colour) in FILES.items():
        write("file." + kind,
              '<path d="M10 7a3 3 0 0 1 3-3h15l11 11v26a3 3 0 0 1-3 3H13a3 3 0 0 1-3-3z" fill="#FFFFFF" stroke="#A9B1BC" stroke-width="1.5"/>'
              '<path d="M28 4v8a3 3 0 0 0 3 3h8z" fill="#D5DAE1"/>' + shape(paths(src, glyph + "_24_filled"), colour, "translate(12.5 17) scale(1)"))
    for icon, glyph in UI.items():
        write("ui." + icon, shape(paths(src, glyph + "_24_regular"), "#000000", "scale(2)"))
    for icon, (glyph, colour) in NOTICES.items():
        write("ui." + icon, shape(paths(src, glyph), colour, "scale(2)"))
    # first and last page: two chevrons
    for icon, glyph in (("chevron.first", "chevron_left"), ("chevron.last", "chevron_right")):
        d = paths(src, glyph + "_24_regular")
        write("ui." + icon, shape(d, "#000000", "translate(-7 0) scale(2)") + shape(d, "#000000", "translate(7 0) scale(2)"))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(sys.argv[1])
