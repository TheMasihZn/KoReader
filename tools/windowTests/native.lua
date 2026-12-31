-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Android screens in windows (apps/kos/nativewindow.lua) against a launcher that only writes down what it is told.
dofile(DIR .. "/pre.lua")
local U = require("ui/uimanager")
local Reg = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local WS = require("apps/kos/workspace")
local N = require("apps/kos/nativewindow")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(c, m) n = n + 1 if not c then f = f + 1 L("FAIL", m) end end
local function shot(k) Screen:shot(OUT .. "/" .. TAG .. "-" .. k .. ".png") end

local opened, closed, plan, events = {}, {}, "", {}
N.attach(function(name, text)
    if name == "nativeState" then return "1 moved"
    elseif name == "nativeOpen" then opened[#opened + 1] = require("apps/kos/qstate").decode(text)
    elseif name == "nativePlace" then plan = text
    elseif name == "nativeClose" then closed[#closed + 1] = text
    elseif name == "nativeTake" then local s = table.concat(events, "\n") events = {} return s end
end)
local function say(id, name, text) events[#events + 1] = id .. "\t" .. name .. "\t" .. (text or "") N.wake() end
local function line(id)
    for l in plan:gmatch("[^\n]+") do
        local i, rect, flags, opacity, parts = l:match("^(.-);(.-);(.-);(.-);([^;]*)")
        if i == id then
            local x, y, w, h = rect:match("(%d+),(%d+),(%d+),(%d+)")
            return { rect = Geom:new{ x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) }, flags = flags,
                opacity = tonumber(opacity), parts = parts, whole = parts == rect }
        end
    end
end
local function app(id) for _, a in ipairs(Reg:getApps()) do if a.id == id then return a end end end
local function win() return W.list[#W.list] end
local function inside(a, b) return a.x >= b.x and a.y >= b.y and a.x + a.w <= b.x + b.w and a.y + a.h <= b.y + b.h end

local steps = {}
local function add(x) steps[#steps + 1] = x end
local I, S, id, dialog
add(function() check(app("intellij"), "IntelliJ is an app now") Reg:launch(app("intellij"), { split = { place = "float" }, force = true }) end)
add(function() end)
add(function()
    I = win() id = opened[1] and opened[1].id
    check(#opened == 1 and opened[1].component == "dev.apkintellij.MainActivity", "opened once")
    local l = line(id)
    check(l and l.parts:find("|") and not l.parts:find("|.*|") and l.flags == "tf", "in front, all but the grip: " .. plan)
    check(l and inside(l.rect, I.rect) and l.rect.w > I.rect.w - 60 * Screen:getDPI() / 160, "on the content area " .. plan .. " in " .. table.concat({ I.rect.x, I.rect.y, I.rect.w, I.rect.h }, ","))
    check(l and I.title_bar.dimen and not l.rect:intersect(I.title_bar.dimen):contains(I.title_bar.dimen), "the bar stays free")
    shot("alone")
    Reg:launch(app("intellij")) check(#opened == 1 and win() == I, "one IntelliJ")
end)
add(function() S = Reg:launch(app("studio"), { split = { place = "float" }, force = true }) S = win() end)
add(function() end)
add(function()
    local l = line(id)
    check(l and not l.whole and l.flags == "t", "behind another window: " .. plan)
    shot("covered")
    say(id, "focus")
end)
add(function() end)
add(function() local l = line(id) check(l and l.flags == "tf" and I.workspace.focused == I, "touched inside: in front " .. plan)
    dialog = require("ui/widget/confirmbox"):new{ text = "A question over everything" } U:show(dialog) end)
add(function() end)
add(function() local l = line(id) check(l and l.flags == "" and not l.whole, "a question takes the touches " .. plan) U:close(dialog) end)
add(function() end)
add(function() check(line(id) and line(id).flags == "tf", "back " .. plan) S:close(true)
    local r = I.rect:copy() say(id, "three-start", (r.x + 100) .. "," .. (r.y + 100) .. ",1")
    say(id, "three-move", (r.x + 100) .. "," .. (r.y + 100) .. ",0.9") say(id, "three-end", (r.x + 100) .. "," .. (r.y + 100) .. ",0.8") I._was = r end)
add(function() end)
add(function() check(I.rect.w < I._was.w, "three fingers inside resize it " .. I._was.w .. " " .. I.rect.w)
    local l = line(id) check(l and inside(l.rect, I.rect), "the screen follows") W.place(I, "left") end)
add(function() end)
add(function() local l = line(id) check(I.place == "left" and l and inside(l.rect, I.rect), "docked " .. plan) shot("docked") say(id, "hide") end)
add(function() end)
add(function() check(plan == "" and #closed == 0, "put away, still running " .. plan) Reg:launch(app("intellij"), { force = true }) end)
add(function() end)
add(function() check(line(id), "shown again") W.newDesktop() end)
add(function() end)
add(function() check(plan == "", "not on another desktop " .. plan) W.switchDesktop(1) end)
add(function() end)
add(function() check(line(id), "back on its desktop") I:close() check(closed[1] == id, "closed by the bar") end)
add(function() end)
add(function() check(plan == "", "gone") Reg:launch(app("intellij"), { force = true }) end)
add(function() end)
add(function() check(#opened == 2 and opened[2].id ~= id, "opens again under a new name") local l = line(opened[2].id)
    check(l and l.whole, "full size " .. plan) say(opened[2].id, "closed") end)
add(function() end)
add(function() check(not N.find("intellij") and #closed == 1, "closed from inside") for _, w in ipairs(W.list) do check(w.kos_app.id ~= "intellij", "out of the list") end end)

-- a file for IntelliJ: a new one starts with it; an open one got it from the launcher and only comes to the front
local function ide(extras) say("program", "open", require("apps/kos/qstate").encode{ id = "MainActivity", title = "Main", icon = "",
    component = "dev.apkintellij.MainActivity", action = "", data = "", extras = extras }) end
local ide_n
add(function() ide_n = #opened ide{ ["dev.apkintellij.OPEN"] = "/sdcard/Q/a.kt" } end)
add(function() end)
add(function() check(#opened == ide_n + 1 and opened[#opened].extras["dev.apkintellij.OPEN"] == "/sdcard/Q/a.kt", "IntelliJ starts with the file") ide{} end)
add(function() end)
add(function() check(#opened == ide_n + 1 and N.find("intellij"), "the open IntelliJ is used") N.find("intellij"):close(true) Reg:launch(app("intellij"), { force = true }) end)
add(function() end)
add(function() check(not (opened[#opened].extras or {})["dev.apkintellij.OPEN"], "the file is not opened twice") N.find("intellij"):close(true) end)

local P, add_k, add_id, add_x
local function program(fresh) say("program", "open", require("apps/kos/qstate").encode{ id = "unios-app:calc", title = "Calculator", icon = "",
    component = "zn.masih.apps.LinuxAppActivity", action = "", data = "unios-app:calc", extras = { ["zn.masih.apps.ID"] = "calc" }, fresh = fresh }) end
add(function() program(true) end)
add(function() P = N.find("unios-app:calc") local o = opened[#opened]
    check(P and P.title == "Calculator" and o.component == "zn.masih.apps.LinuxAppActivity" and o.extras["zn.masih.apps.ID"] == "calc", "a program gets a window")
    say(o.id, "title", "Calc 2") end)
add(function() check(P.title == "Calc 2", "its title " .. P.title) P.title_bar.on_close() end)
add(function() check(not N.find("nothing") and plan == "", "put away") local k = #opened program(false) add_k = k end)
add(function() check(#opened == add_k and N.find("unios-app:calc") == P and line(opened[#opened].id), "comes back running") add_id = opened[#opened].id program(true) end)
add(function() check(#opened == add_k + 1 and opened[#opened].id ~= add_id and closed[#closed] == add_id and N.find("unios-app:calc") == P and line(opened[#opened].id),
    "started anew in the same window") P:close(true) end)
add(function() require("apps/kos/closedwindows").event("open", "unios-app:calc") end)
add(function() check(N.find("unios-app:calc"), "from recents after a restart") N.find("unios-app:calc"):close(true)
    require("apps/kos/dialogplace").install() G_reader_settings:delSetting("kos_dialog_places")
    dialog = require("ui/widget/confirmbox"):new{ text = "One" } U:show(dialog) end)
add(function() dialog.movable:_moveBy(60, 90) add_x = { dialog.movable.dimen.x + 60, dialog.movable.dimen.y + 90 } U:setDirty(dialog, "ui") end)
add(function() check(math.abs(dialog.movable.dimen.x - add_x[1]) <= require("apps/kos/ui/quantum").rows(1) / 2 + 3 and math.abs(dialog.movable.dimen.y - add_x[2]) <= require("apps/kos/ui/quantum").rows(1) / 2 + 3, "moved, to the nearest lines") add_x = { dialog.movable.dimen.x, dialog.movable.dimen.y } U:close(dialog) dialog = require("ui/widget/confirmbox"):new{ text = "Two" } U:show(dialog) end)
add(function() local d = dialog.movable.dimen check(math.abs(d.x - add_x[1]) < 2 and math.abs(d.y - add_x[2]) < 2, "the next dialog is where the last was " .. d.x .. "," .. d.y) U:close(dialog) end)

-- a split keyboard over an Android screen: what it covers is seen in its gap
local note
local function offKeys(where) -- nothing of the Android screen lies on the keys
    local K = require("apps/kos/kbdplace")
    local parts, bad = (plan:match("^[^\n;]*;[^;]*;[^;]*;[^;]*;([^;\n]*)") or ""), nil
    for x, y, w, h in parts:gmatch("(%-?%d+),(%-?%d+),(%d+),(%d+)") do
        for _, k in ipairs(K.keyRects(K.get())) do
            if require("apps/kos/overlap").touch({ x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) }, k) then bad = x .. "," .. y .. "," .. w .. "," .. h end
        end
    end
    check(not bad, "off the keys, " .. where .. ": " .. tostring(bad))
end
add(function() G_reader_settings:saveSetting("keyboard_lens", true) G_reader_settings:saveSetting("keyboard_mode", "split") G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
    Reg:launch(app("intellij"), { force = true, split = { place = "tile", max = true } }) end)
add(function() end)
add(function()
    note = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
    U:show(note) note:onShowKeyboard()
end)
for _ = 1, 3 do add(function() end) end
add(function()
    local LensView = require("apps/kos/lensview")
    local map = LensView.active()
    if require("apps/kos/kbdplace").mode() ~= "split" or not map then L("no split keyboard at this size") return end
    local last = plan:match("^[^\n]*;([^;]+)$") or ""
    local count, low = 0, 0
    for x, y, w, h in last:gmatch("([%d%.%-]+),([%d%.%-]+),([%d%.%-]+),([%d%.%-]+),[^|]+") do
        count, low = count + 1, math.max(low, tonumber(y) + tonumber(h))
        check(tonumber(x) >= map.bounds.x - 1 and tonumber(x) + tonumber(w) <= map.bounds.x + map.bounds.w + 1, "a piece lies in the free room")
    end
    check(count > 1 and low > map.band.y + map.mouth.h / 2, "pieces for the gap: " .. count .. " " .. plan:sub(1, 200))
    offKeys("over a window") shot("keyboard")
    note:onCloseKeyboard() U:close(note)
end)
add(function() end)
add(function() check(not plan:match(";%d+%.%d,"), "no pieces without a keyboard " .. plan:sub(1, 200)) N.find("intellij"):close(true) end)

-- the same on the desktop, whose icons make room for the keyboard by themselves
add(function() U:broadcastEvent(require("ui/event"):new("ShowAppLauncher")) end)
add(function() end)
add(function() Reg:launch(app("intellij"), { force = true, split = { place = "bottom" } }) end)
add(function() end)
add(function()
    note = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
    U:show(note) note:onShowKeyboard()
end)
for _ = 1, 3 do add(function() end) end
add(function()
    offKeys("on the desktop") shot("desktopKeyboard")
    if require("apps/kos/kbdplace").mode() == "split" and N.find("intellij") then
        check(require("apps/kos/lensview").active(), "on the desktop: a window under the keyboard is seen in the gap")
        check(plan:match(";%d+%.%d,"), "on the desktop: pieces " .. plan:sub(1, 200))
    end
    note:onCloseKeyboard() U:close(note)
end)
add(function() N.find("intellij"):close(true) end)

local i = 0
local function step()
    i = i + 1
    if not steps[i] then L(n .. " checks, " .. f .. " failed") U:quit(0) return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then f = f + 1 L("ERROR step " .. i, err) end
    U:scheduleIn(0.3, step)
end
step()
