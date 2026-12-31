-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Search with many hits over the resting keyboard: whole above it, and typing goes on at the end.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_keyboard_open", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local UIManager = require("ui/uimanager")
local Device = require("device")
Device.hasKeys = function() return true end
local Screen, Dock = Device.screen, require("ui/dock")
local is = Device.isAndroid
Device.isAndroid = function(self) return debug.getinfo(2, "S").source:find("ui/dock.lua", 1, true) and true or is(self) end
if true then G_reader_settings:saveSetting("kos_ui_scale", 170) end
require("apps/kos/scaling").install(Device)
Dock.install()
local Taskbar = require("apps/kos/wintaskbar") Taskbar.hosted = true Dock.setReserve(Taskbar.height())
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local Search = require("apps/kos/usearch")
-- two files of the same name, told apart by their folder
local real = Search.index
Search.places = function() return { { label = "Home", path = OUT .. "/same-" .. TAG } } end
os.execute("mkdir -p '" .. OUT .. "/same-" .. TAG .. "/a/b' && cd '" .. OUT .. "/same-" .. TAG .. "' && touch same.record a/b/same.record only.record")
local folders = {} for _, it in ipairs(real(true)) do if it.name == "same.record" then folders[#folders + 1] = it.folder end end
table.sort(folders) check(table.concat(folders, " ") == "Home Home/a/b", "folders of the hits: " .. table.concat(folders, " "))
do -- UniOS's cache holds only copies
    local data = require("datastorage"):getDataDir()
    os.execute("mkdir -p '" .. data .. "/cache/inside' && touch '" .. data .. "/cache/inside/copied.record'")
    Search.places = function() return { { label = "Data", path = data } } end
    local copies = 0 for _, it in ipairs(real(true)) do if it.name == "copied.record" then copies = copies + 1 end end
    check(copies == 0, "copies in the cache are not found: " .. copies)
end
do -- the word list comes from the APK on a phone
    local ST, root = require("apps/kos/swipetype"), OUT .. "/q-" .. TAG
    G_reader_settings:saveSetting("q_root", root) os.execute("mkdir -p '" .. root .. "/keyboard'")
    local f = io.open(root .. "/keyboard/words-en.tsv", "w") f:write("not\t900\nnote\t800\nof\t700\nthe\t5000\n") f:close() ST.models.en = nil check(ST.model("en"), "word list")
end
local heard = {} require("apps/kos/wordfeed").emit = function(w) heard[#heard + 1] = w.word end
Search.index = function() local t = {} for i = 1, 9 do t[i] = { name = "note" .. i, label = "app" } end return t end
local function dlg() for i = #UIManager._window_stack, 1, -1 do local w = UIManager._window_stack[i].widget if w.dialog_frame then return w end end end
local function kb() return require("apps/kos/kbdplace").keyboard end
local function shot(name) UIManager:forceRePaint(); (Screen.full_bb or Screen.bb):writePNG(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local steps = {
    function() require("apps/kos/startpage").go() end,
    function() kb():addChar("n") end,
    function() kb():addChar("o") end,
    function() UIManager:forceRePaint() end,
    function() shot("hits") local d = dlg()
        check(#d.buttons > 2, "hits are there") log("rows", #d.buttons)
        local f, _w, whole = d.dialog_frame.dimen, Dock.size()
        local least = #d.buttons <= 3 and f.h > d[1].dimen.h -- not even one hit fits: bent into the gap of a split keyboard
        check(least and require("apps/kos/kbdplace").overlays() or f.y >= 0 and f.y + f.h <= whole - kb().dimen.h, "ends at " .. (f.y + f.h) .. ", the keyboard begins at " .. (whole - kb().dimen.h))
        log("charpos", dlg()._input_widget.charpos, "area", dlg()[1].dimen.h, "frame", f.y, f.h)
        kb():addChar("t") check(kb()._sw_typed == "not", "the word so far: " .. tostring(kb()._sw_typed)) end,
    function() check(dlg():getInputText() == "not", "typed on at the end: " .. dlg():getInputText()) end,
    function() check(kb()._sw_typed == nil, "a new keyboard") kb():addChar(" ") check(table.concat(heard, " ") == "not", "finished words: " .. table.concat(heard, " ")) log(n .. " checks, " .. failed .. " failed") UIManager:quit(0) end,
}
local i = 0
local function step() i = i + 1 local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) log(n .. " checks, " .. (failed + 1) .. " failed") UIManager:quit(1) return end
    if steps[i + 1] then UIManager:scheduleIn(1.5, step) end end
step()
