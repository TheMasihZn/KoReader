-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The book of UniOS (apps/kos/book.lua, plugins/book.koplugin). BOOK_ZIP=<made by tools/book.py pages>
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Book, Docs, DocPage = require("apps/kos/book"), require("apps/kos/docs"), require("apps/kos/docpage")
local lfs = require("libs/libkoreader-lfs")
local n, failed, page, opened = 0, 0, nil, nil
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function read(path) local f = io.open(path, "rb") local s = f and f:read("*a") if f then f:close() end return s end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-book-" .. name .. ".png") end
local open = DocPage.open
DocPage.open = function(path, subtitle) opened = path page = open(path, subtitle) return page end
local zip, folder = assert(os.getenv("BOOK_ZIP"), "BOOK_ZIP=<made by tools/book.py pages>"), nil
local function press(dialog, text)
    for _i, row in ipairs(dialog.buttons) do for _j, b in ipairs(row) do if b.text == text then return b.callback() end end end
    check(false, "no button " .. text)
end
local app, file
local steps = {
    function()
        app = require("apps/filemanager/filemanager").instance.book
        check(app, "the program is loaded")
        local listed = 0
        for _i, z in ipairs(Docs.PAGES) do if z == Book.PAGES then listed = listed + 1 end end
        check(listed == 1, "its pages are listed once: " .. listed)
        Docs.PAGES = { zip }
        folder = Docs.folder()
        os.execute("rm -rf '" .. folder .. "' '" .. folder .. "/../book'")
        app:launchApp()
        shot("menu")
        press(UIManager:getTopmostVisibleWidget(), require("gettext")("Read"))
    end,
    "wait", "wait", "wait", "wait", "wait", "wait", "wait", "wait",
    function()
        check(opened == folder .. "/book.md", "the book opens: " .. tostring(opened))
        check(read(folder .. "/book-here.md"):find("این دستگاه", 1, true), "the page of this device is written")
        shot("first")
        page:follow("book-2027-01-01.md")
    end,
    "wait",
    function()
        check(page.path == folder .. "/book-2027-01-01.md", "a day opens from it: " .. tostring(page.path))
        shot("day")
        page:follow("book.md")
        page:follow("book-onlyVisible.md")
    end,
    "wait",
    function()
        check(page.path == folder .. "/book-onlyVisible.md", "a chapter opens")
        shot("part")
        page.window:close()
        app:say()
        local dialog = UIManager:getTopmostVisibleWidget()
        dialog:setInputText("حرف اول\nline two")
        press(dialog, require("gettext")("Write"))
    end,
    "wait",
    function()
        check(opened == folder .. "/book-here.md", "what was said is shown at once: " .. tostring(opened))
        shot("here")
        for f in lfs.dir(folder .. "/../book") do if f:find("%.record$") then file = folder .. "/../book/" .. f end end
        check(file, "the device's own file")
        check(not Book.say("  \n "), "nothing said, nothing written")
        local f = io.open(file, "ab") f:write('{"did":"sa') f:close() -- a power cut
        check(Book.say("after"), "written after it")
        local words = Book.read(read(file))
        check(#words == 2 and words[1].words == "حرف اول\nline two" and words[2].words == "after", "both are there")
        check(read(file):sub(1, 25) == "---record\ntype: book\n---\n", "the head")
        os.execute("cp '" .. file .. "' '" .. OUT .. "/device.record'")
        page.window:close()
    end,
}
steps[#steps + 1] = function() log(("%d checks, %d failed"):format(n, failed)) UIManager:quit(failed) end
local function run(i)
    if not steps[i] then return end
    if steps[i] ~= "wait" then
        local ok, err = xpcall(steps[i], debug.traceback)
        if not ok then log("ERROR", "step " .. i, err) UIManager:quit(1) return end
    end
    UIManager:scheduleIn(0.6, function() run(i + 1) end)
end
run(1)
