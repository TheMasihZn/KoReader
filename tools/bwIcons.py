#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Makes the black-and-white icon set of UniOS: one vector icon per app and one per menu line.

    pip install fonttools
    npm pack @fluentui/svg-icons && tar xzf fluentui-svg-icons-*.tgz
    python3 tools/bwIcons.py package/icons [folder of the Android launcher's assets]

Glyphs: Microsoft Fluent UI System Icons (MIT, resources/icons/FLUENT_LICENSE).
Writes resources/icons/mdlight/kos.app.<app id>.svg (a filled black glyph) and
kos.menu.<menu id>.svg (a black glyph in lines). With a second folder it also writes the ones the Android start
screen (kolauncher) needs there, as app.<id>.svg and menu.<id>.svg.

Every file holds nothing but <path> elements with absolute M/L/C/Z commands on a 48 x 48 sheet, so the
Android launcher can draw them without an SVG library.
Used by apps/kos/appicons.lua. The user's own icons (data folder/icons) come before these.
"""
import os
import re
import sys

from fontTools.pens.basePen import BasePen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "resources", "icons", "mdlight")

# app id of UniOS (apps/kos/appregistry.lua): Fluent glyph. No glyph is used twice.
APPS = {
    "files": "folder", "continue": "book_open", "history": "history", "favorites": "star", "collections": "library",
    "search": "search", "dictionary": "book_letter", "wikipedia": "globe", "audio": "speaker_2",
    "windows": "window_multiple", "plainlist": "apps_list", "settings": "settings", "focus": "timer", "gemma": "chat_sparkle",
    "canvas": "draw_shape", "logcat": "document_text", "debugger": "bug", "share": "share_android",
    "phase": "data_trending", "restbot": "bot", "idetouchpad": "cursor_click", "entropy": "scales", "alphabet": "text_font", "handwriting": "signature", "livestate": "globe_arrow_forward",
    "formulas": "math_formula", "themes": "paint_brush", "quicktoggles": "options", "reminders": "alert",
    "servicecenter": "server", "terminal": ">_", "colabai": "rocket", "errorinbox": "error_circle",
    "frames": "slide_multiple", "voicewave": "mic", "voicenotes": "mic_record", "experiments": "beaker", "ideoutputs": "branch_fork",
    "studio": "code_block", "latexsymbols": "math_symbols", "sheets": "table_simple", "latexview": "eye",
    "jsonview": "braces", "keyboardlayout": "keyboard", "readingcomfort": "lightbulb", "appinstaller": "apps_add_in",
    "pendulums": "pulse", "animator": "fire", "bodies": "planet", "dice": "DICE", "music": "music_note_2", "djai": "guitar", "models": "brain", "gaze": "eye_tracking", "lockscreen": "phone_lock", "modules": "layer_diagonal", "tasks": "gauge", "updates": "arrow_sync", "lightlab": "flash", "energy": "battery_charge", "icons": "image_edit", "viewer3d": "cube",
    "characters": "emoji", "snapshot": "camera", "versions": "document_multiple", "texteditor": "note_edit", "httpinspector": "plug_connected",
    "SSH": "lock_closed", "qrclipboard": "qr_code", "whatsbuilt": "text_bullet_list_square", "completeness": "checkmark", "gdrive": "cloud",
    "assistant": "person_voice", "zorinremote": "desktop", "voxelroom": "cube_multiple", "privbridge": "shield",
    # apps that only the Android start screen has
    "allapps": "grid", "devices": "phone_laptop", "traffic": "arrow_bidirectional_up_down", "laptop": "laptop", "connect": "phone_link_setup", "hostwindows": "desktop_arrow_right", "cluster": "molecule", "latex": "math_format_professional",
    "q": "brain_circuit", "keyboard": "keyboard_layout_float", "qtodo": "task_list_square_ltr", "screencam": "video",
    "recordplayer": "play_circle", "visualizer": "device_eq", "controlpanel": "table_settings", "koreader": "book_open_globe",
    "intellij": "code", "reader": "book", "claude": "sparkle", "gemini": "star_emphasis", "send": "send",
    "drive": "cloud_arrow_up", "linux": "window_apps", "java": "drink_coffee", "python": "code_circle",
    "shell": "window_dev_tools", "app": "app_generic", "record": "record", "locktouch": "hand_right_off", "masterrecord": "document_table",
}

# id of a menu line (frontend/ui/elements/*_menu_order.lua, or a name used in apps/kos/appicons.lua): Fluent glyph
MENUS = {
    "about": "info", "advanced_settings": "wrench_screwdriver", "alm": "chat_help", "android_back_button": "arrow_hook_up_left",
    "android_haptic_feedback": "phone_vibrate", "android_volume_keys": "speaker_settings", "auto_frontlight": "brightness_high",
    "autodim": "brightness_low", "autoshutdown": "power", "autostandby": "pause", "autosuspend": "weather_moon",
    "autoturn": "arrow_autofit_width", "autowarmth": "temperature", "back_in_filemanager": "folder_arrow_left",
    "back_in_reader": "book_arrow_clockwise", "back_to_exit": "sign_out", "backspace_as_back": "backspace",
    "battery_statistics": "battery_charge", "book_info": "book_information", "book_map": "map", "book_shortcuts": "book_star",
    "android_bars": "phone_status_bar", "book_status": "book_pulse", "bookmark_browser": "bookmark_multiple", "bookmark_browsing_mode": "bookmark_search",
    "bookmark_search": "document_search", "bookmarks": "bookmark", "bookmarks_settings": "book_toolbox",
    "calibre": "library", "change_font": "text_font", "charging_led": "battery_warning", "cloudstorage": "cloud",
    "collections": "collections", "color_rendering": "color", "cover_events": "tablet", "coverimage": "image",
    "developer_options": "window_dev_tools", "device": "phone", "device_status_alarm": "alert_badge", "dictionary_lookup": "book_letter",
    "dictionary_lookup_history": "history", "dictionary_settings": "book_contacts", "djvu_render_mode": "image_multiple",
    "doc_setting_tweak": "document_edit", "document": "document", "document_auto_save": "save", "document_end_action": "flag",
    "document_metadata_arc": "archive", "document_metadata_location": "folder_link", "document_metadata_location_move": "folder_swap",
    "document_settings": "document_toolbox", "exit": "dismiss_circle", "exit_menu": "door_arrow_left", "exporter": "arrow_export",
    "external_keyboard": "usb_plug", "favorites": "star", "file_ext_assoc": "document_link", "file_search": "folder_search",
    "file_search_results": "clipboard_search", "filebrowser_settings": "folder_open", "filemanager": "folder",
    "filemanager_display_mode": "grid", "filemanager_settings": "folder_people", "find_book_in_calibre_catalog": "book_search",
    "follow_links": "link", "font_ui_fallbacks": "text_change_case", "frontlight": "lightbulb", "fullscreen": "full_screen_maximize",
    "fulltext_search": "search", "fulltext_search_findall_results": "text_bullet_list", "fulltext_search_settings": "search_visual",
    "gesture_intervals": "timer", "gesture_manager": "tap_double", "gesture_overview": "tap_single", "go_to": "location",
    "go_to_next_location": "arrow_forward", "go_to_previous_location": "arrow_reply", "handmade_hidden_flows": "eye_off",
    "handmade_settings": "pen", "handmade_toc": "text_number_list_ltr", "help": "question_circle", "hide_nonlinear_flows": "filter",
    "highlight_options": "highlight", "history": "clock", "ignore_battery_optimizations": "battery_saver", "ignore_hold_corners": "crop",
    "ignore_open_sleepcover": "tablet_speaker", "ignore_sleepcover": "laptop", "keep_alive": "heart_pulse", "keyboard_layout": "keyboard",
    "language": "local_language", "language_support": "translate", "long_press": "cursor_click", "main": "home",
    "mass_storage_actions": "usb_stick", "mass_storage_settings": "storage", "menu_activate": "navigation", "more_tools": "toolbox",
    "move_to_archive": "archive_arrow_back", "navi": "compass_northwest", "navi_settings": "arrow_move", "navigation": "directions",
    "network": "globe", "network_after_wifi_action": "wifi_3", "network_before_wifi_action": "wifi_lock",
    "network_dismiss_scan": "wifi_warning", "network_info": "server", "network_powersave": "leaf_one", "network_proxy": "router",
    "network_restore": "arrow_clockwise", "network_wifi": "wifi_1", "news_downloader": "news", "night_mode": "dark_theme",
    "opds": "database", "open_last_document": "book_open", "open_previous_document": "book_clock",
    "opening_page_location_stack": "stack", "ota_update": "arrow_sync", "page_browser": "document_multiple",
    "page_map": "document_page_number", "page_overlap": "document_copy", "page_turns": "book_coins", "pageturn_power": "arrow_next",
    "panel_zoom_options": "zoom_in", "partial_rerendering": "arrow_repeat_all", "patch_management": "patch",
    "physical_buttons_setup": "radio_button", "plugin_management": "puzzle_piece", "plugins_disable_external": "plug_disconnected",
    "plus_menu": "add_circle", "poweroff": "power", "press": "tap_double", "profiles": "person", "progress_sync": "cloud_sync",
    "qrclipboard": "qr_code", "quick_toggles": "options", "quickstart_guide": "rocket", "read_timer": "hourglass", "reader": "book",
    "reboot": "arrow_counterclockwise", "report_bug": "bug", "restart_koreader": "arrow_reset", "reverse_sorting": "arrow_sort_up",
    "screen": "desktop", "screen_disable_double_tap": "tap_single", "screen_dpi": "scale_fit", "screen_eink_opt": "device_eq",
    "screen_notification": "alert", "screen_rotation": "orientation", "screen_timeout": "clock_alarm", "screensaver": "image_shadow",
    "screenshot": "screenshot", "scrolling": "arrow_bidirectional_up_down", "search": "search", "search_menu": "search_square",
    "search_settings": "search_info", "selection_text": "cursor", "set_render_style": "paint_brush", "setting": "settings",
    "show_filter": "filter", "skim_dialog_position": "position_to_front", "skim_to": "fast_forward", "sleep": "sleep", "sort_by": "arrow_sort",
    "sort_ignore_articles": "text_sort_ascending", "sort_mixed": "arrow_shuffle", "speed_reading_module_perception_expander": "top_speed",
    "ssh": "lock_closed", "start_bq": "beaker", "start_content_selection": "select_all_on", "start_with": "play",
    "statistics": "data_bar_vertical", "status_bar": "table_bottom_row", "style_tweaks": "color_line", "switch_zoom_mode": "page_fit",
    "synchronize_time": "clock_arrow_download", "system_statistics": "pulse", "table_of_contents": "text_bullet_list_tree",
    "taps_and_gestures": "swipe_right", "terminal": ">_", "text_editor": "note_edit", "time": "calendar_clock",
    "toc_alt_toc": "text_bullet_list_square", "toc_items_font_size": "text_font_size", "toc_items_per_page": "text_line_spacing",
    "toc_items_show_chapter_length": "ruler", "toc_items_with_dots": "more_horizontal", "toc_ticks_level_ignore": "timeline",
    "toggle_bookmark": "bookmark_add", "tools": "wrench", "translate_current_page": "translate_auto", "translation_settings": "globe_search",
    "typeset": "text_paragraph", "typography": "text_t", "units": "ruler", "up": "arrow_up", "version": "tag", "vocabbuilder": "learning_app",
    "wallabag": "bookmark", "wikipedia_history": "book_clock", "wikipedia_lookup": "globe_search", "wikipedia_settings": "globe_shield",
    # lines of UniOS's own menus, and what words in a line stand for (AppIcons.WORDS)
    "open": "open", "pin": "pin", "unpin": "pin_off", "adddesktop": "desktop_arrow_right", "icon": "image_edit", "wallpaper": "wallpaper",
    "windows": "window_multiple", "close": "dismiss", "delete": "delete", "rename": "rename", "copy": "copy", "cut": "cut",
    "paste": "clipboard_paste", "new": "add", "edit": "edit", "reload": "arrow_clockwise", "sidebyside": "layout_column_two",
    "fullscreenapp": "maximize", "default": "home_checkmark", "android": "phone_screen_time", "send": "send", "off": "toggle_left",
    "on": "toggle_right", "download": "arrow_download", "upload": "arrow_upload", "font": "text_font", "size": "resize", "color": "color",
    "sound": "speaker_2", "voice": "mic", "ai": "sparkle", "app": "apps", "move": "arrow_move", "minimize": "subtract", "reset": "arrow_undo",
    "folder": "folder", "file": "document", "list": "list", "view": "eye", "lock": "lock_closed", "account": "person_circle",
    "book": "book_open", "page": "document_one_page", "battery": "battery_5", "light": "weather_sunny", "margin": "padding_left",
    "math": "math_formula", "play": "play", "pause": "pause", "step": "next_frame", "parameters": "slide_settings",
    "latexsource": "document_code", "music": "music_note_2", "bodies": "planet", "debug": "bug", "share": "share", "mail": "mail", "pulldown": "panel_top_gallery",
}

# what the Android start screen shows
LAUNCHER_APPS = """locktouch allapps djai models gaze lockscreen privbridge devices traffic laptop latex q keyboard qtodo screencam recordplayer visualizer controlpanel koreader intellij
 reader claude gemini send drive linux java python shell app""".split()
LAUNCHER_MENUS = """default edit send reload android pulldown sidebyside fullscreenapp about pin unpin icon reset open""".split()

# drawn here, because Fluent has no such glyph (24 x 24 sheet)
OWN = {">_": "M5.2 6.6L6.8 5L13.4 11.6L6.8 18.2L5.2 16.6L10.2 11.6Z M12.5 16.4L20 16.4L20 18.6L12.5 18.6Z",
       "DICE": "M6.5 3L17.5 3C19.43 3 21 4.57 21 6.5L21 17.5C21 19.43 19.43 21 17.5 21L6.5 21C4.57 21 3 19.43 3 17.5L3 6.5C3 4.57 4.57 3 6.5 3ZM9.35 7.80C9.35 6.94 8.66 6.25 7.80 6.25C6.94 6.25 6.25 6.94 6.25 7.80C6.25 8.66 6.94 9.35 7.80 9.35C8.66 9.35 9.35 8.66 9.35 7.80Z M17.75 7.80C17.75 6.94 17.06 6.25 16.20 6.25C15.34 6.25 14.65 6.94 14.65 7.80C14.65 8.66 15.34 9.35 16.20 9.35C17.06 9.35 17.75 8.66 17.75 7.80Z M13.55 12.00C13.55 11.14 12.86 10.45 12.00 10.45C11.14 10.45 10.45 11.14 10.45 12.00C10.45 12.86 11.14 13.55 12.00 13.55C12.86 13.55 13.55 12.86 13.55 12.00Z M9.35 16.20C9.35 15.34 8.66 14.65 7.80 14.65C6.94 14.65 6.25 15.34 6.25 16.20C6.25 17.06 6.94 17.75 7.80 17.75C8.66 17.75 9.35 17.06 9.35 16.20Z M17.75 16.20C17.75 15.34 17.06 14.65 16.20 14.65C15.34 14.65 14.65 15.34 14.65 16.20C14.65 17.06 15.34 17.75 16.20 17.75C17.06 17.75 17.75 17.06 17.75 16.20Z"}


def num(v):
    return ("%.2f" % v).rstrip("0").rstrip(".") or "0"


class AbsolutePen(BasePen):
    """Collects a path as absolute M, L, C and Z commands."""
    def __init__(self):
        super().__init__(None)
        self.out = []

    def _add(self, letter, *points):
        self.out.append(letter + " ".join(num(c) for p in points for c in p))

    def _moveTo(self, p): self._add("M", p)
    def _lineTo(self, p): self._add("L", p)
    def _curveToOne(self, a, b, c): self._add("C", a, b, c)
    def _closePath(self): self.out.append("Z")
    def _endPath(self): pass


def glyph(src, name, scale, move):
    own = OWN.get(name.rsplit("_24_", 1)[0])
    if own:
        found = [own]
    else:
        with open(os.path.join(src, name + ".svg"), encoding="utf-8") as f:
            found = re.findall(r'<path[^>]*\sd="([^"]+)"', f.read())
    pen = AbsolutePen()
    for d in found:
        parse_path(d, TransformPen(pen, (scale, 0, 0, scale, move, move)))
    return "".join(pen.out)


def svg(*paths):
    body = "".join('<path fill="%s" d="%s"/>' % p for p in paths)
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48">%s</svg>\n' % body


def write(folder, name, text):
    with open(os.path.join(folder, name + ".svg"), "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def main(src, launcher=None):
    missing = [g + style for table, style in ((APPS, "_24_filled"), (MENUS, "_24_regular")) for g in table.values()
               if g not in OWN and not os.path.exists(os.path.join(src, g + style + ".svg"))]
    if missing:
        raise SystemExit("not in the Fluent package: " + " ".join(missing))
    twice = sorted(g for g in set(APPS.values()) if list(APPS.values()).count(g) > 1)
    if twice:
        raise SystemExit("two apps share a glyph: " + " ".join(twice))
    if launcher:
        os.makedirs(launcher, exist_ok=True)
    for app, name in APPS.items():
        text = svg(("#000", glyph(src, name + "_24_filled", 2, 0)))
        write(OUT, "kos.app." + app, text)
        if launcher and app in LAUNCHER_APPS:
            write(launcher, "app." + app, text)
    for line, name in MENUS.items():
        text = svg(("#000", glyph(src, name + "_24_regular", 2, 0)))
        write(OUT, "kos.menu." + line, text)
        if launcher and line in LAUNCHER_MENUS:
            write(launcher, "menu." + line, text)


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
