-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The nine rules (functions/motionRules.function) in the running system: what moves, that it ends exactly in the picture
-- that was painted, that a touch ends it, and that nothing moves with the setting off.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_app_drawer", false) -- its taps are meant for an empty folder
require("apps/filemanager/filemanager").instance.file_chooser:updateItems()
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Motion = require("apps/kos/ui/motion")
local time = require("ui/time")
local n, failed = 0, 0
local offAtFirst = not Motion.enabled() -- masih, 2026-12-30: the fire at the start is the only animation
G_reader_settings:saveSetting("kos_motion", true) -- what follows tries the movements for whoever switches them on
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local Sky = require("apps/kos/ui/sky")
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function send(kind, x, y, more)
    local g = { ges = kind, pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, relative = { x = 0, y = 0 }, distance = 0, time = time.now() }
    for k, v in pairs(more or {}) do g[k] = v end
    UIManager:sendEvent(Event:new("Gesture", g))
end
local function same(a, b) -- the clock on the taskbar may go on
    local d = Motion.changed(a, b)
    return d == nil or d.y >= Screen:getHeight() - require("apps/kos/winstyle").dp(48)
end
-- What the screen would show without any movement, painted anew.
local function truth()
    UIManager:setDirty("all", "ui")
    UIManager:forceRePaint()
    return Screen.bb:copy()
end
local function steps(list)
    local i = 0
    local function go()
        i = i + 1
        if not list[i] then
            log(("%d checks, %d failed"):format(n, failed))
            return UIManager:quit(failed == 0 and 0 or 1)
        end
        local ok, err = xpcall(list[i][2], debug.traceback)
        if not ok then check(false, list[i][1] .. ": " .. tostring(err)) end
        UIManager:scheduleIn(list[i][3] or 0.7, go)
    end
    go()
end
-- Looks at the movement once it has begun: tasks wait for its end, so this rides on the frames.
local watched
local frame = UIManager._checkTasks
UIManager._checkTasks = function(self)
    if watched and Motion.running() then
        watched.frames = watched.frames + 1
        watched.first = watched.first or time.now()
        if watched.frames == 4 and watched.shot then watched.seen = Sky.present(Screen.bb) end -- written later: that takes long
    end
    local wait, at = frame(self)
    if watched and watched.first and not watched.last and not Motion.running() then watched.last = time.now() end
    return wait, at
end
local function watch(name) watched = { frames = 0, shot = name } end
local function moved(what)
    if watched.seen then watched.seen:writePNG(OUT .. "/" .. TAG .. "-" .. watched.shot .. ".png") watched.seen = nil end
    check(watched.frames >= 3, what .. " moves: " .. watched.frames .. " frames")
    local took = watched.last and watched.first and time.to_ms(watched.last - watched.first) or 0
    check(took > 60 and took < 600, what .. " takes " .. took .. " ms")
    check(not Motion.running(), what .. " has ended")
    local seen = Screen.bb:copy()
    check(same(seen, truth()), what .. " ends in the true picture")
end
local W, H = Screen:getWidth(), Screen:getHeight()
local before, dialog, plain
local ConfirmBox, ButtonDialog, InfoMessage = require("ui/widget/confirmbox"), require("ui/widget/buttondialog"), require("ui/widget/infomessage")

-- a window with one list that is longer than itself
local Button, VerticalGroup, Scroll = require("ui/widget/button"), require("ui/widget/verticalgroup"), require("ui/widget/container/scrollablecontainer")
local list, holder, button
local function listWindow()
    local rows = VerticalGroup:new{}
    for i = 1, 60 do rows[i] = Button:new{ text = "Line " .. i, width = W, bordersize = 0, align = "left", callback = function() end } end
    holder = require("ui/widget/container/inputcontainer"):new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = H }, covers_fullscreen = true, name = "motion test" }
    list = Scroll:new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = math.floor(H * 0.8) }, show_parent = holder, rows }
    button = Button:new{ icon = "kos.win.maximize", callback = function() end, show_parent = holder, width = 90 }
    local frame_ = require("ui/widget/container/framecontainer"):new{ background = require("ffi/blitbuffer").COLOR_WHITE, bordersize = 0, width = W, height = H,
        VerticalGroup:new{ align = "left", list, button } }
    holder[1] = frame_
    UIManager:show(holder)
end

steps{
    { "a question opens", function()
        UIManager:forceRePaint()
        before = Screen.bb:copy()
        watch("open")
        send("touch", W * 0.2, H * 0.7)
        send("tap", W * 0.2, H * 0.7)
        dialog = ConfirmBox:new{ text = "Delete this file?", ok_text = "Delete" }
        UIManager:show(dialog)
    end },
    { "it stands", function()
        moved("a question")
        shot("question")
        local function light(page) -- what the eye sees there, over a patch, because the gradient has a little noise
            local seen, sum = Sky.present(page), 0
            for i = 0, 31 do for j = 0, 31 do sum = sum + seen:getPixel(3 + i, math.floor(H / 3) + j):getColorRGB32().b end end
            seen:free()
            return math.floor(sum / 1024 + 0.5)
        end
        local a, b = light(before), light(Screen.bb)
        check(b < a * 0.75, "the rest is darker: " .. a .. " to " .. b)
        UIManager:setDirty("all", "ui")
        UIManager:forceRePaint()
        check(light(Screen.bb) == b, "and does not get darker with every repaint")
        dialog.second = ConfirmBox:new{ text = "Really?" }
        UIManager:show(dialog.second)
    end },
    { "a second question", function()
        check(same(Screen.bb:copy(), truth()), "two questions: one darkness")
        shot("second")
        UIManager:close(dialog.second)
    end },
    { "it closes", function()
        watch("close")
        UIManager:close(dialog)
    end },
    { "gone", function()
        moved("closing")
        check(same(before, Screen.bb), "after closing everything is as before")
    end },
    { "a touch ends a movement", function()
        send("tap", 100, 100)
        dialog = ButtonDialog:new{ buttons = { { { text = "One" } }, { { text = "Two" } } } }
        UIManager:show(dialog)
        UIManager:_repaint()
        check(Motion.running(), "the menu is moving")
        local d = dialog.movable.dimen
        check(math.abs(d.x - 76) < 200 and d.y < H / 3, "a menu opens beside the finger: " .. d.x .. "," .. d.y)
        send("touch", W - 5, H - 5)
        check(not Motion.running(), "the touch ended it")
        check(same(Screen.bb:copy(), truth()), "in the finished picture")
        UIManager:close(dialog)
    end },
    { "work after a message", function()
        G_reader_settings:saveSetting("kos_navbar", false) -- without the fixed line for messages (statusline.lua)
        dialog = InfoMessage:new{ text = "Loading…" }
        UIManager:show(dialog)
        UIManager:forceRePaint()
        check(not Motion.running() and dialog.movable.dimen.w > 0, "before slow work nothing moves")
        shot("loading")
        check(type(dialog._work_done) == "function", "it has the bubbles")
    end },
    { "message gone", function() UIManager:close(dialog) end },
    { "a list", listWindow },
    { "past the end", function()
        local x, y = W * 0.3, H * 0.2
        send("touch", x, y)
        for i = 1, 5 do send("pan", x, y + i * 40, { relative = { x = 0, y = i * 40 } }) end
        check(list._scroll_offset_y < 0 and list._scroll_offset_y > -200, "above the first line it gives way: " .. list._scroll_offset_y)
        UIManager:_repaint()
        shot("rubber")
        watch("back")
        send("pan_release", x, y + 200, { relative = { x = 0, y = 200 } })
    end },
    { "came back", function()
        check(list._scroll_offset_y == 0, "the list is at its start again")
        moved("coming back")
        send("touch", W * 0.3, H * 0.4)
        for i = 1, 5 do send("pan", W * 0.3, H * 0.4 - i * 40, { relative = { x = 0, y = -i * 40 } }) end
        check(list._scroll_offset_y == 200, "the list follows the finger: " .. list._scroll_offset_y)
        send("pan_release", W * 0.3, H * 0.4 - 200, { relative = { x = 0, y = -200 } })
        check(list._scroll_offset_y == 200, "and stays where it was let go")
        list:_scrollBy(0, -200)
    end },
    { "a swipe at the start", function()
        watch("swipe")
        send("swipe", W * 0.3, H * 0.2, { direction = "south", distance = 300 })
    end },
    { "icon", function()
        moved("a swipe past the end")
        watch("icon")
        button:setIcon("kos.win.restore", 90)
        UIManager:setDirty(holder, "ui")
    end },
    { "pulse", function()
        moved("an icon")
        watch("pulse")
        UIManager:show(require("ui/widget/notification"):new{ text = "Saved", timeout = 5 })
    end },
    { "after the pulse", function()
        moved("a pulse")
        UIManager:close(holder)
    end },
    { "a menu with many choices", function()
        local rows, chosen = {}, 9
        for i = 1, 11 do rows[i] = { { text = "Choice " .. i, checked_func = function() return i == chosen end, callback = function() end } } end
        dialog = ButtonDialog:new{ title = "Sort", buttons = rows }
        UIManager:show(dialog)
        check(#dialog.buttons == 7, "five, the chosen one and More: " .. #dialog.buttons)
        check(dialog.buttons[6][1].text == "Choice 9", "the chosen one is seen")
        check(dialog.buttons[7][1].text:find("5", 1, true) ~= nil, dialog.buttons[7][1].text)
    end },
    { "more", function()
        shot("few")
        watch("more")
        dialog.buttons[7][1].callback()
    end },
    { "all of them", function()
        check(#dialog.buttons == 11, "all choices: " .. #dialog.buttons)
        moved("the menu that grows")
        shot("all")
        UIManager:close(dialog)
        check(ButtonDialog.fold({ {}, {}, {} }) == nil, "a short menu stays as it is")
    end },
    { "a program", function()
        local AR = require("apps/kos/appregistry")
        for _, a in ipairs(AR:getApps()) do if a.id == "pendulums" then AR:launch(a, { force = true }) end end
        Motion.press{ x = 10, y = 10, w = 50, h = 50 }
    end },
    { "play and pause", function()
        local function look(w, text, depth)
            if type(w) ~= "table" or depth > 14 then return end
            if w.text == text and w.callback then return w end
            for i = 1, #w do local hit = look(w[i], text, depth + 1) if hit then return hit end end
        end
        local window = require("apps/kos/windows").list[1]
        local b = look(window, "Play", 0)
        check(b ~= nil, "there is a Play button")
        local d = b.dimen
        dialog = window
        dialog.runs, dialog.look = Motion.stats.runs, look
        send("touch", d.x + d.w / 2, d.y + d.h / 2)
        send("tap", d.x + d.w / 2, d.y + d.h / 2)
    end, 0.15 },
    { "it plays", function()
        check(Motion.stats.runs > dialog.runs, "Play turns into Pause through a blur")
        check(dialog.look(dialog, "Pause", 0) ~= nil, "and it plays")
    end },
    { "closed", function() dialog:close(true) end },
    { "off", function()
        G_reader_settings:saveSetting("kos_motion", false)
        check(offAtFirst, "without the setting nothing moves")
        check(not Motion.enabled(), "the setting is read")
        local runs = Motion.stats.runs
        dialog = ConfirmBox:new{ text = "Off?" }
        send("tap", 100, 100)
        UIManager:show(dialog)
        UIManager:_repaint()
        check(Motion.stats.runs == runs, "with the setting off nothing moves")
        UIManager:close(dialog)
        G_reader_settings:saveSetting("kos_motion", true)
    end },
    { "eink", function()
        local Device = require("device")
        local was = Device.hasEinkScreen
        Device.hasEinkScreen = function() return true end
        local runs, dark = Motion.stats.runs, Screen.bb:getPixel(3, math.floor(H / 3)):getColor8().a
        dialog = ConfirmBox:new{ text = "E-ink?" }
        send("tap", 100, 100)
        UIManager:show(dialog)
        UIManager:_repaint()
        check(Motion.stats.runs == runs, "nothing moves on e-ink")
        check(Screen.bb:getPixel(3, math.floor(H / 3)):getColor8().a == dark, "and nothing darkens there")
        UIManager:close(dialog)
        UIManager:forceRePaint()
        Device.hasEinkScreen = was
        log(("frames %d, slowest %.1f ms"):format(Motion.stats.frames, Motion.stats.worst * 1000))
    end },
}
