-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A program that has a sheet of the endless table for itself reaches its four corners: no window bar, no Home of its sandbox behind it,
-- no empty strip; on the whole screen, in its sheet, and above the keyboard. A second window in it has a bar, so that it can be closed.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Screen, Registry = Device.screen, require("apps/kos/appregistry")
local Dock, Rest = require("ui/dock"), require("apps/kos/restkeyboard")
local is = Device.isAndroid
Device.isAndroid = function(self) return debug.getinfo(2, "S").source:find("ui/dock.lua", 1, true) and true or is(self) end
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
G_reader_settings:saveSetting("kos_keyboard_open", false)
require("apps/kos/scaling").install(Device)
Dock.install()
local Taskbar = require("apps/kos/wintaskbar") Taskbar.hosted = true Dock.setReserve(Taskbar.height())
G_reader_settings:saveSetting("kos_win_controls", "bottom")
G_reader_settings:saveSetting("kos_ratio_settings", 0.5) -- a shape kept for the window on the screen must not shrink it here
G_reader_settings:saveSetting("kos_wall_own", os.getenv("OWN") ~= "0")
Device.hasEinkScreen = function() return false end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(what) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. what .. ".png") end
local ASK = [[local W, S = require("apps/kos/windows"), require("device").screen
    local w = W.list[#W.list]
    if not w then return #W.list end
    local r = w.workspace and "pane" or "window"
    local f = w[1] and w[1][1] or w[1]
    local s = f and f.getSize and f:getSize() or w.dimen
    return #W.list, r, s.w, s.h, S:getWidth(), S:getHeight(), w.title_bar and w.title_bar:getHeight() or 0]]
local wall, i, ids = nil, 0, os.getenv("OWN") == "0" and { "settings", "dice" } or { "settings", "files", "dice", "texteditor" }
local function ask(s) if s.own then return s:ask("run", ASK) end return s:run(loadstring(ASK)) end
local function whole(p, how)
    local s = wall.live[p.id]
    local count, kind, w, h, W, H, bar = ask(s)
    log(p.app, how, tostring(count), tostring(kind), tostring(w), tostring(h), tostring(W), tostring(H), tostring(bar))
    if p.app == "files" or p.app == "texteditor" then -- the first screen itself, and first of all the question which file
        local bar = [[return tostring(require("apps/filemanager/filemanager").instance._win_bar)]]
        if s.own then check(s:ask("run", bar) == "nil", "Files has no bar, " .. how) end
        return
    end
    check(count == 1 and kind == "window" and w == W and h == H and bar == 0, p.app .. " fills it, " .. how)
end
local function step()
    i = i + 1 if os.getenv("ONE") and i > 1 then i = 99 end
    local id = ids[i]
    if not id then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(0) end
    local p = wall:show(id)
    if type(p) ~= "table" then log(id, "opens elsewhere") return step() end
    local function go()
        local s = wall.live[p.id]
        if not s or s.starting then return UIManager:scheduleIn(0.1, go) end
        UIManager:scheduleIn(0.6, function()
            if wall.full then wall:detach(true) end
            whole(p, "in its sheet")
            shot(id .. "-sheet")
            wall:snap(p)
            UIManager:scheduleIn(0.8, function()
                check(wall.full == p.id, id .. " on the whole screen")
                whole(p, "on the whole screen")
                shot(id .. "-full")
                G_reader_settings:saveSetting("kos_keyboard_open", true)
                Rest.update()
                UIManager:scheduleIn(0.8, function()
                    check(Rest.isUp(), "the keyboard is open")
                    whole(p, "above the keyboard")
                    shot(id .. "-keys")
                    G_reader_settings:saveSetting("kos_keyboard_open", false)
                    Rest.update()
                    if id == "settings" then
                        local two = [[local R = require("apps/kos/appregistry") R:launch(R.app("settings"), { force = true })]]
                        if s.own then s:ask("run", two) else s:run(loadstring(two)) end
                        local count, _k, _w, _h, _W, _H, bar = ask(s)
                        check(count == 2 and bar > 0, "a second window in it has a bar")
                    end
                    if wall.full then wall:detach(true) end
                    wall:close(p, true)
                    UIManager:scheduleIn(0.1, step)
                end)
            end)
        end)
    end
    go()
end
Rest.install()
Registry:launch(Registry.app("wall"))
UIManager:scheduleIn(1, function() wall = require("apps/kos/wall").current step() end)
