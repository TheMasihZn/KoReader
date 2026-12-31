-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Files goes into our own file types like into a folder (apps/kos/packages.lua).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local lfs = require("libs/libkoreader-lfs")
local Archiver = require("ffi/archiver")
local Packages = require("apps/kos/packages")
local FilesWindow = require("apps/kos/fileswindow")
local root = require("ffi/util").realpath(OUT) .. "/inside-" .. TAG
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function top() return UIManager:getTopmostVisibleWidget() end
local function write(path, text) local f = io.open(path, "wb") f:write(text) f:close() end
local function read(path) local f = io.open(path, "rb") local s = f and f:read("*a") if f then f:close() end return s end
local function zip(path, files)
    local w = Archiver.Writer:new()
    w:open(path, "zip")
    w:setZipCompression("store")
    for i = 1, #files, 2 do w:addFileFromMemory(files[i], files[i + 1], os.time()) end
    w:close()
end
local window, view, list
local function names()
    local out = {}
    for _, item in ipairs(list.item_table) do if not item.is_go_up then out[#out + 1] = item.text end end
    return table.concat(out, " ")
end
local function item(name)
    for _, i in ipairs(list.item_table) do if i.text == name then return i end end
    check(false, name .. " is in: " .. names())
    return {}
end
local function tap(name) return list:onMenuSelect(item(name)) end
local function address()
    local out = {}
    for _, s in ipairs(Packages.segments(list.path, function(p) return view:getPathSegments(p) end)) do out[#out + 1] = s.text end
    return table.concat(out, "/")
end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-inside-" .. name .. ".png") end
local function button(text)
    for _, row in ipairs(top().buttons or {}) do for _, b in ipairs(row) do if b.text == text then return b end end end
end
local before
local steps = {
    function()
        os.execute("rm -rf '" .. root .. "'; mkdir -p '" .. root .. "/out'")
        write(root .. "/note.record", "---record\ntype: record\nmood: calm\n---\nWhat I thought.\n")
        zip(root .. "/inner.record", { "header.yaml", "type: record\n", "frames/0001.txt", "x", ".hidden", "h" })
        zip(root .. "/talk.chat", { "header.yaml", "type: chat\n", "ignored.csv", "a,b\n", "records/one.record", read(root .. "/inner.record") })
        zip(root .. "/tool.qap", { "index.html", "<p>hi</p>", ".versions/1/index.html", "<p>old</p>", "tool.desktop", "[Desktop Entry]\n", "Tool.desktop", "other" })
        write(root .. "/add.function", "=== add.description ===\nAdds.\n\n=== add.input ===\n1 2\n")
        write(root .. "/level.q", "#!q 1 Q2 phi=2\n@prompt\nRead me.\n@csv index\na,b\n")
        write(root .. "/broken.chat", "PK\3\4 not really")
        write(root .. "/plain.txt", "text")
        window = FilesWindow.open(root)
    end,
    function() view = window.files_view list = view.file_chooser shot("folder") tap("talk.chat") end,
    function()
        list = view.file_chooser
        check(names() == "records/ header.yaml ignored.csv", "a .chat like a folder: " .. names())
        check(address():match("inside%-[^/]+/talk%.chat$") and not address():find("cache"), "the address is the real one: " .. address())
        shot("chat")
        tap("records/")
    end,
    function() tap("one.record") end,
    function()
        check(names() == "frames/ .hidden header.yaml", "a package in a package, hidden files too: " .. names())
        check(address():match("talk%.chat/records/one%.record$"), "its address: " .. address())
        shot("nested")
        view:createFolder()
    end,
    function()
        check(top().text and top().text:find("one.record", 1, true), "nothing is made inside")
        UIManager:close(top())
        view:showDeleteFileDialog(list.path .. "/header.yaml")
        check(top().text and top().text:find("one.record", 1, true) and not top().ok_callback, "nothing is deleted inside")
        UIManager:close(top())
        view:cutFile(list.path .. "/header.yaml")
        UIManager:close(top())
        check(not view.clipboard, "nothing is cut")
        view:copyFile(list.path .. "/header.yaml")
        list:onFolderUp()
    end,
    function()
        check(address():match("talk%.chat/records$"), "up from the inner one: " .. address())
        list:onFolderUp()
    end,
    function() list:onFolderUp() end,
    function()
        check(list.path == root, "up from a package is its folder: " .. list.path)
        view.title_bar:go("back")
    end,
    function()
        check(address():match("talk%.chat$"), "back goes in again: " .. address())
        list:changeToPath(root .. "/out")
        view:pasteFileFromClipboard()
    end,
    function()
        check(read(root .. "/out/header.yaml") == "type: record\n", "a file copied out")
        list:changeToPath(root)
        list:showFileDialog(item("tool.qap"))
    end,
    function()
        shot("menu")
        local b = button("Look inside")
        check(b, "a program can be looked into from its menu")
        if b then b.callback() end
    end,
    function()
        check(names():find(".versions/", 1, true) and names():find("(2)", 1, true), "a .qap with its old versions, no name lost: " .. names())
        shot("qap")
        list:changeToPath(root)
        tap("note.record")
    end,
    function()
        check(names() == "body.yaml header.yaml" or names() == "body.txt header.yaml", "a record that is a text: " .. names())
        check(read(list.path .. "/header.yaml") == "type: record\nmood: calm\n", "its header")
        list:onFolderUp()
        tap("add.function")
    end,
    function()
        check(names() == "add.description add.input", "a .function: " .. names())
        list:changeToPath(root)
        list:showFileDialog(item("level.q"))
        local b = button("Look inside")
        check(b, "a .q too")
        if b then b.callback() end
    end,
    function()
        check(names() == "00 start.txt 01 prompt.md 02 index.csv", "the parts of a .q: " .. names())
        shot("q")
        list:changeToPath(root)
        write(root .. "/note.record", "---record\ntype: record\nmood: glad now\n---\nMore.\n")
        tap("note.record")
    end,
    function()
        check((read(list.path .. "/header.yaml") or ""):find("glad"), "a changed file is read again")
        list:changeToPath(root)
        list:showFileDialog(item("plain.txt"))
        check(not button("Look inside"), "a plain text has no inside")
        UIManager:close(top())
        before = top()
        tap("broken.chat")
    end,
    function()
        check(list.path == root, "a broken package doesn't move Files")
        if top() ~= before then UIManager:close(top()) end
        for i = 1, 12 do
            write(root .. "/r" .. i .. ".record", "---record\nn: " .. i .. "\n---\n")
            Packages.folder(root .. "/r" .. i .. ".record")
        end
        local kept = 0
        for id in lfs.dir(require("datastorage"):getDataDir() .. "/cache/inside") do if id:match("^%x+$") then kept = kept + 1 end end
        check(kept <= Packages.KEEP + 1, "old copies go: " .. kept)
        list:changeToPath(require("ffi/util").realpath(require("datastorage"):getDataDir() .. "/cache/inside"))
        check(not list.path:find("cache/inside", 1, true), "a copy that is gone leads home")
        os.execute("rm -rf '" .. root .. "'")
        log(("%d checks, %d failed"):format(n, failed))
        UIManager:quit(failed)
    end,
}
local function run(i)
    if not steps[i] then return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", "step " .. i, err) UIManager:quit(1) return end
    UIManager:scheduleIn(0.5, function() run(i + 1) end)
end
run(1)
