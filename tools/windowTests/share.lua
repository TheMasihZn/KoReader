-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Sharing files through Q from Explorer (apps/kos/qshare.lua).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Explorer = require("apps/kos/winexplorer")
local fm = require("apps/filemanager/filemanager").instance
local root = OUT .. "/share-" .. TAG
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function top() return UIManager:getTopmostVisibleWidget() end
local function write(path, text) local f = io.open(path, "wb") f:write(text) f:close() end
local function read(path) local f = io.open(path, "rb") if not f then return end local s = f:read("*a") f:close() return s end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function hold(chooser, name)
    for _, item in ipairs(chooser.item_table) do if item.text == name then return chooser:showFileDialog(item) end end
    check(false, name .. " is in the list")
end
local function button(dialog, text)
    for _, row in ipairs(dialog and dialog.buttons or {}) do
        for _i, b in ipairs(row) do if b.text == text then return b end end
    end
end
local function press(dialog, text)
    local b = button(dialog, text)
    check(b, "there is a button " .. text)
    if b then b.callback() end
end
local big = ("0123456789abcdef"):rep(300000) -- 4.8 MB: several pieces
local q, window, published
local steps = {
    function()
        os.execute("rm -rf '" .. root .. "'; mkdir -p '" .. root .. "/files/folder' '" .. root .. "/Q'")
        write(root .. "/files/big.bin", big) write(root .. "/files/a.txt", "one") write(root .. "/files/my.key", "secret")
        write(root .. "/files/folder/b.txt", "two") write(root .. "/files/folder/.env", "secret")
        q = fm.q
        check(q, "the Q plugin is there")
        q.root = root .. "/Q"
        q.dispatchAsyncTransport = function() published = (published or 0) + 1 return "test" end -- nothing leaves this computer
        fm.file_chooser:changeToPath(root .. "/files")
    end,
    function() hold(fm.file_chooser, "big.bin") end,
    function() shot("share-menu") press(top(), "Share through Q") end,
    function() end, function() end,
    function()
        shot("share-done")
        check(top().text and top().text:find("big.bin is now in Q", 1, true), "it says so: " .. tostring(top().text))
        check(read(root .. "/Q/Shared/big.bin") == big and read(root .. "/files/big.bin") == big, "copied whole, the original stays")
        check(not read(root .. "/Q/Shared/big.bin.qpart"), "no half file is left")
        top().ok_callback() UIManager:close(top())
    end,
    function() end,
    function()
        check(fm.file_chooser.path == root .. "/Q/Shared", "Show opens Shared: " .. fm.file_chooser.path)
        check(published, "the sync was started")
        hold(fm.file_chooser, "big.bin")
    end,
    function() press(top(), "Devices with this file") end,
    function()
        check(top().text and top().text:find("on 1 of 1 devices", 1, true), "where it is: " .. tostring(top().text))
        UIManager:close(top())
        fm.file_chooser:changeToPath(root .. "/files")
        hold(fm.file_chooser, "my.key")
    end,
    function() press(top(), "Share through Q") end,
    function() end,
    function()
        check(top().text and top().text:find("passwords or keys", 1, true), "keys are not shared: " .. tostring(top().text))
        UIManager:close(top())
        fm:onToggleSelectMode()
        fm.selected_files[root .. "/files/a.txt"] = true
        fm.selected_files[root .. "/files/folder"] = true
        fm.selected_files[root .. "/files/big.bin"] = true
        fm.title_bar:setRightIcon("check")
        UIManager:setDirty(fm, "ui")
    end,
    function() shot("share-select") Explorer.shareSelected(fm) end,
    function() end, function() end,
    function()
        check(not fm.selected_files, "the selection has ended")
        local text = top().text or ""
        check(text:find("a.txt is now", 1, true) and text:find("folder is now", 1, true) and text:find("big.bin was shared already", 1, true), "several: " .. text)
        check(text:find("Left out: 1", 1, true), "and one left out")
        check(read(root .. "/Q/Shared/folder/b.txt") == "two" and not read(root .. "/Q/Shared/folder/.env"), "a folder without its secrets")
        UIManager:close(top())
        write(root .. "/files/a.txt", "three")
        window = require("apps/kos/fileswindow").open(root .. "/files")
    end,
    function() hold(window.files_view.file_chooser, "a.txt") end,
    function()
        local menu = top()
        press(menu, "Share through Q")
        check(top() ~= menu, "the menu of a window closes")
    end,
    function() end, function() end,
    function()
        check(read(root .. "/Q/Shared/a (2).txt") == "three" and read(root .. "/Q/Shared/a.txt") == "one", "nothing in Q is overwritten")
        top().ok_callback() UIManager:close(top())
    end,
    function()
        check(window.files_view.file_chooser.path == root .. "/Q/Shared", "Show stays in the window that was used")
        shot("share-window")
        window:close(true)
    end,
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
