local U=require("ui/uimanager") for i=#U._window_stack,2,-1 do local w=U._window_stack[i].widget if not w.toast then U:close(w) end end
G_reader_settings:saveSetting("kos_win_controls","top")
G_reader_settings:saveSetting("kos_make_room",false)
