-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The Close button keeps the program: in UniOS's list, and in Android's recents through the launcher.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_make_room", true)
local U = require("ui/uimanager")
local Reg = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local C = require("apps/kos/closedwindows")
local FM = require("apps/filemanager/filemanager")
local Q = require("apps/kos/qstate")
local Screen = require("device").screen
local n, f = 0, 0
local function L(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(c, m) n = n + 1 if not c then f = f + 1 L("FAIL", m) end end
local function app(id) for _, a in ipairs(Reg:getApps()) do if a.id == id then return a end end end
local function open(id) Reg:launch(app(id), { force = true }) return W.list[#W.list] end
local added, removed = {}, {}
C.attach(function(name, text)
    if name == "recentsState" then return "1"
    elseif name == "recentsAdd" then added[#added + 1] = Q.decode(text)
    elseif name == "recentsRemove" then removed[#removed + 1] = text end
end)
local steps = {}
local function add(x) steps[#steps + 1] = x steps[#steps + 1] = function() end end
local A, B, was
add(function() FM:showFiles(DIR .. "/..") for _, id in ipairs{ "studio", "formulas", "themes", "pendulums" } do G_reader_settings:delSetting("kos_place_" .. id) end end)
add(function() A = open("studio") end)
add(function() A.mark = "same" was = A.rect:copy() A.title_bar.on_close()
    check(#W.list == 0 and #C.list == 1 and C.list[1].win == A, "put away")
    check(added[1] and added[1].id == "studio" and added[1].w == was.w and added[1].title == A.title, "in recents")
    check(added[1] and io.open(added[1].icon, "rb"), "with an icon") end)
add(function() local w = open("studio") check(w == A and w.mark == "same", "the same window again")
    check(removed[1] == "studio" and #C.list == 0, "out of recents")
    check(A.rect.w == was.w and A.rect.h == was.h and A.rect.x == was.x, "as large and where it was") end)
add(function() Screen:shot(OUT .. "/" .. TAG .. "-again.png") B = open("formulas") end)
add(function() A.private = true A.title_bar.on_close() B.title_bar.on_close() check(#W.list == 0 and #C.list == 2, "both away")
    check(added[2].private == true and not added[1].private and not added[3].private, "no picture of a private window") A.private = nil C.event("open", "studio") end)
add(function() check(#W.list == 1 and W.list[1] == A and W.isActive(A), "opened from recents") local ended B.on_close = function() ended = true end
    C.event("gone", "formulas") check(ended and #C.list == 0, "swiped away: ended") C.event("open", "formulas") end)
add(function() check(#W.list == 2 and W.list[2].kos_app.id == "formulas" and W.list[2] ~= B, "an entry of an earlier start opens the program")
    B = W.list[2] W.toFront(B.workspace) B.workspace:toggleMaximize(B) end)
add(function() W.newInstance(B) end)
add(function() local two = W.list[#W.list] check(two ~= B and two.kos_instance == 2, "a second window") two.title_bar.on_close()
    check(C.list[1] and C.list[1].id == "formulas#2", "has its own entry") C.KEEP = 0 A.title_bar.on_close()
    check(C.list[2] and not C.list[2].win and not C.list[1].win, "too many: ended, entries stay") C.KEEP = 5
    W.showSwitcher() Screen:shot(OUT .. "/" .. TAG .. "-list.png") end)
add(function() local m = U:getTopmostVisibleWidget() Screen:shot(OUT .. "/" .. TAG .. "-list.png") local seen = 0
    for _, i in ipairs(m.item_table) do if i.closed then seen = seen + 1 end end check(seen == 2, "listed " .. seen) U:close(m)
    C.event("open", "studio") end)
add(function() check(W.list[#W.list].kos_app.id == "studio" and W.list[#W.list] ~= A, "started again") end)
local i = 0
local function step()
    i = i + 1
    if not steps[i] then L(n .. " checks, " .. f .. " failed") U:quit(0) return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then f = f + 1 L("ERROR step " .. i, err) end
    U:scheduleIn(0.3, step)
end
step()
