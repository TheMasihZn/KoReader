-- Files in more than one place at once, and choosing a file in it (apps/kos/filesview.lua, choosefile.lua).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Explorer = require("apps/kos/winexplorer")
local ChooseFile = require("apps/kos/choosefile")
local FileChooser = require("ui/widget/filechooser")
local fm = require("apps/filemanager/filemanager").instance
local root = OUT .. "/chooser-" .. TAG
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function top() return UIManager:getTopmostVisibleWidget() end
local function job() return top().choosing end
local function write(path, text) local f = io.open(path, "w") f:write(text or "x") f:close() end
local function names(list)
    local out = {}
    for _, item in ipairs(list.item_table) do
        if not item.is_go_up then out[#out + 1] = item.text end -- there without a touch screen only
    end
    return table.concat(out, " ")
end
local function tap(name)
    local list = job().view.file_chooser
    for _, item in ipairs(list.item_table) do
        if item.text == name then return list:onMenuSelect(item) end
    end
    check(false, name .. " is in the list")
end
local got
local function took(paths) got = #paths .. ":" .. table.concat(paths, "|"):gsub(root:gsub("%p", "%%%0"), "") end
local function choose(request) got = nil request.start = request.start or root Explorer.choose(request, took) end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local window, data
local steps = {
    function()
        os.execute("rm -rf '" .. root .. "'; mkdir -p '" .. root .. "/sub'")
        for _, name in ipairs{ "a.txt", "b.java", "c.kt", "sub/d.txt" } do write(root .. "/" .. name) end
        choose{ mode = "open" }
    end,
    function() check(names(job().view.file_chooser) == "sub/ a.txt b.java c.kt", "all files are shown: " .. names(job().view.file_chooser)) check(not job():result(), "no answer yet") tap("a.txt") end,
    function() shot("choose") check(got == nil and job():result()[1] == root .. "/a.txt", "one tap picks") tap("a.txt") end,
    function() check(got == "1:/a.txt" and not (top() and top().choosing), "a second tap takes it") choose{ mode = "open", multiple = true, extensions = { "java", "kt" }, start = root .. "/gone/x" } end,
    function()
        check(names(job().view.file_chooser) == "sub/ b.java c.kt", "only the endings asked for, in the nearest folder: " .. names(job().view.file_chooser))
        tap("c.kt") tap("b.java") job():toggleAll()
    end,
    function() check(names(job().view.file_chooser):find("a.txt"), "all files on request") job():confirm() end,
    function() check(got == "2:/c.kt|/b.java", "several: " .. tostring(got)) choose{ mode = "save", name = "a.txt" } end,
    function() job():confirm() check(got == nil and top().ok_callback, "asks before replacing") top().ok_callback() UIManager:close(top()) end,
    function() check(got == "1:/a.txt", "saves") choose{ mode = "folder" } end,
    function() tap("sub/") end,
    function() shot("folder") check(job().view.title_bar.path == root .. "/sub", "goes into a folder") job().view.title_bar:go("back") end,
    function() check(job():result()[1] == root, "and back") top():close() end,
    function()
        check(got == "0:", "closed: nothing chosen")
        got = nil
        UIManager:show(require("ui/widget/pathchooser"):new{ select_directory = false, path = root, onConfirm = function(p) took{ p } end })
    end,
    function() tap("b.java") job():confirm() end,
    function()
        check(got == "1:/b.java", "KOReader's own choosers are this window")
        data = require("datastorage"):getDataDir() .. "/pick"
        os.execute("mkdir -p '" .. data .. "'")
        write(data .. "/t1.request", '{"id":"t1","mode":"any","title":null,"extensions":null,"start":"' .. root .. '"}')
        check(ChooseFile.intent("kos:pick/t1") and not ChooseFile.answer("../t1"), "a request of another program")
    end,
    function() top():close() end,
    function()
        local f = io.open(data .. "/t1.answer")
        check(f and require("json").decode(f:read("*a")).paths[1] == nil, "answered with nothing")
        if f then f:close() end
        fm.file_chooser:changeToPath(root)
        window = require("apps/kos/fileswindow").open(root)
    end,
    function() -- a new file in the browser below shows in the window, and the other way round
        write(root .. "/new.txt")
        fm.file_chooser:refreshPath()
    end,
    function()
        check(names(window.files_view.file_chooser):find("new.txt"), "a window follows the browser")
        os.remove(root .. "/new.txt")
        window.files_view.file_chooser:refreshPath()
    end,
    function()
        check(not names(fm.file_chooser):find("new.txt"), "the browser follows a window")
        window.files_view:cutFile(root .. "/sub/d.txt")
        check(fm.clipboard == root .. "/sub/d.txt", "one clipboard")
        fm:pasteFileFromClipboard()
    end,
    function()
        check(names(window.files_view.file_chooser):find("d.txt") and not fm.clipboard, "cut in one, pasted in the other")
        window.files_view:onToggleSelectMode()
        check(window.files_view.selected_files and not fm.selected_files, "each has its own selection")
        window.files_view:onToggleSelectMode()
        window.files_view:onSetReverseSorting(true)
    end,
    function()
        check(names(fm.file_chooser) == names(window.files_view.file_chooser) and names(fm.file_chooser):find("^d.txt") == nil, "one sort order")
        window.files_view:onSetReverseSorting(false)
        window = require("apps/kos/windows").place(window, "float")
    end,
    function()
        check(window.files_view.dimen.w < Screen:getWidth(), "the layout follows the window's size")
        shot("float")
        fm.coverbrowser:setDisplayMode("mosaic_image")
        require("apps/kos/filesview").check()
        require("apps/kos/workspace").instance:toggleMaximize(window)
    end,
    function() end,
    function()
        check(window.files_view._mode == FileChooser.display_mode_type, "covers switched on: built again " .. tostring(window.files_view._mode) .. " " .. tostring(FileChooser.display_mode_type))
        shot("covers")
        fm.coverbrowser:setDisplayMode(nil)
    end,
    function() write(root .. "/outside.txt") os.execute("touch -d '+5 seconds' '" .. root .. "'") end,
    function() end, function() end, function() end, function() end, function() end,
    function()
        check(names(window.files_view.file_chooser):find("outside.txt"), "a change by another program is found")
        window:close(true)
        check(next(require("apps/kos/filesview").open) == nil, "nothing is left open")
<<<<<<< HEAD
    end,
    function()
        check(top().name == "kos_desktop", "the last window closed: the desktop")
        require("apps/kos/windowstate").set("files", { place = "full" }) -- else Files opens in a window again
        ChooseFile.show(root .. "/sub")
    end,
    function() check(fm.file_chooser.path == root .. "/sub", "Files opens where it was asked to: " .. fm.file_chooser.path) end,
=======
        G_reader_settings:saveSetting("kos_place_files", { place = "full" }) -- else Files opens in a window again
        ChooseFile.show(root .. "/sub")
    end,
    function() check(fm.file_chooser.path == root .. "/sub", "Files opens where it was asked to") end,
    function() -- windows that make room are the default: then Files is one of them
        G_reader_settings:saveSetting("kos_make_room", true)
        G_reader_settings:saveSetting("kos_place_files", { place = "float" })
        ChooseFile.show(root)
    end,
    function()
        local pane
        for _, w in ipairs(require("apps/kos/windows").list) do if w.title == root:match("[^/]*$") then pane = w end end
        check(pane and pane.workspace and pane.kos_app.id == "files", "Files opens in a window where it was asked to")
        if pane then pane:close(true) end
        G_reader_settings:saveSetting("kos_make_room", false)
        G_reader_settings:delSetting("kos_place_files")
    end,
>>>>>>> origin/claude/nativeWindows
}
local i = 0
local function step()
    i = i + 1
    if not steps[i] then
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(0)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step " .. i, err) end
    UIManager:scheduleIn(0.7, step)
end
step()
