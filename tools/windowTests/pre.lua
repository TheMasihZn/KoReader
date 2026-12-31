-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local U=require("ui/uimanager") for i=#U._window_stack,2,-1 do local w=U._window_stack[i].widget if not w.toast then U:close(w) end end
G_reader_settings:saveSetting("kos_win_controls","top")
G_reader_settings:saveSetting("kos_truth_secret", { asked = 1 }) -- program Truth asks its question once, at the first start; test fileshare
G_reader_settings:saveSetting("kos_make_room",false)
-- These tests are about something else and were measured without the keyboard that is always open; REST=1 keeps it (test: focus)
G_reader_settings:saveSetting("kos_keyboard_open", os.getenv("REST") ~= nil)
if os.getenv("REST") then G_reader_settings:saveSetting("virtual_keyboard_enabled", true) end
pcall(function() require("apps/kos/restkeyboard").update() end)
