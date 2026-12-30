-- Nothing is done twice (functions/savings.function): with the keyboard open, a program that opens or closes over Home paints
-- Home once, and Files, which lies unseen behind Home, is built anew only when it is seen again and its room has changed.
G_reader_settings:saveSetting("kos_app_drawer", false)
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- this computer has keys
G_reader_settings:saveSetting("kos_keyboard_open", true)
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local W = require("apps/kos/windows")
local FM = require("apps/filemanager/filemanager")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local painted, built = 0, 0
local reinit = FM.reinit
FM.reinit = function(...) built = built + 1 return reinit(...) end
local function home() for _, e in ipairs(UIManager._window_stack) do if e.widget.name == "kos_desktop" then return e.widget end end end
local steps = {
    function() UIManager:broadcastEvent(Event:new("ShowAppLauncher")) end,
    function()
        local h = home()
        check(h, "Home is there")
        check(require("apps/kos/restkeyboard").isUp(), "the keyboard is open")
        local draw = h.draw
        h.draw = function(...) painted = painted + 1 return draw(...) end
        UIManager:broadcastEvent(Event:new("KosOpenApp", "settings")) -- the first time loads it
    end,
    function() for i = #W.list, 1, -1 do UIManager:close(W.list[i]) end end,
    function() painted, built = 0, 0 UIManager:broadcastEvent(Event:new("KosOpenApp", "settings")) end,
    function()
        check(#W.list == 1, "one program is open")
        check(painted == 1, "Home was painted once for the opening, not " .. painted)
        check(built == 0, "Files behind Home was not built anew")
        painted = 0
        for i = #W.list, 1, -1 do local w = W.list[i] if w.close then w:close() else UIManager:close(w) end end
    end,
    function()
        check(painted == 1, "Home was painted once for the closing, not " .. painted)
        check(built == 0, "Files was not built anew for the closing")
        FM.instance.built_for = "another room" -- as when a dock was opened over Home
        FM.instance.room_changed = true
        UIManager:close(home())
    end,
    function()
        check(built == 1, "Files was built for its room when it was seen again, times: " .. built)
        log(("%d checks, %d failed"):format(n, failed))
        UIManager:quit(failed == 0 and 0 or 1)
    end,
}
local function go(i) if steps[i] then UIManager:scheduleIn(1.5, function() steps[i]() go(i + 1) end) end end
go(1)
