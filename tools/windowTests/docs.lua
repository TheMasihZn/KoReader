-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The documentation: a long press opens the page of whatever was pressed, and .md files as pages (apps/kos/docs.lua, apps/kos/docpage.lua).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Docs = require("apps/kos/docs")
local DocPage = require("apps/kos/docpage")
local lfs = require("libs/libkoreader-lfs")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function write(path, text) local f = io.open(path, "wb") f:write(text) f:close() end
local function read(path) local f = io.open(path, "rb") local s = f and f:read("*a") if f then f:close() end return s end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-docs-" .. name .. ".png") end
Docs.PAGES = { assert(os.getenv("DOCS_ZIP"), "DOCS_ZIP=<made by tools/docs.py>") }
local fire_seen
local page, opened, folder
local open = DocPage.open
DocPage.open = function(path, subtitle) opened = path page = open(path, subtitle) return page end
local function took(what, want)
    check(opened and opened:find(want, 1, true), what .. ": " .. tostring(opened))
    opened = nil
    if page and page.window then page.window:close() end
end
local function small(name)
    shot(name)
    local win = page.window.moved_to or page.window
    local bb, d, ink = Screen.bb, page.view.dimen, 0
    for y = d.y, math.min(d.y + d.h, Screen:getHeight()) - 1, 3 do for x = d.x, math.min(d.x + d.w, Screen:getWidth()) - 1, 3 do
        if math.abs(bb:getPixel(x, y):getColor8().a - bb:getPixel(d.x + 1, d.y + 1):getColor8().a) > 60 then ink = ink + 1 end
    end end
    log(name, win.rect and win.rect.w .. "x" .. win.rect.h or "full", "ink", ink, "content", win.content_height, "view", page.view.height)
    check(ink > 100, name .. ": the page is seen")
    local sizes, row = {}, nil
    local function look(w)
        if type(w) ~= "table" or row then return end
        if w.buttons_layout then row = w.buttons_layout[1] return end
        for _i, c in ipairs(w) do look(c) end
    end
    look(page.window.moved_to or page.window)
    check(row and #row == 4, name .. ": four buttons")
    for _i, b in ipairs(row or {}) do if b.told_by ~= "icon" then sizes[#sizes + 1] = b.label_widget.face.orig_size end end
    log(name, "letters", table.concat(sizes, " "))
    for _i, s in ipairs(sizes) do check(s == sizes[1], name .. ": words of one size") end
    check(not win._scroller, name .. ": the window has no second scroll area")
end
local function hold(pos) return { ges = "hold", pos = require("ui/geometry"):new{ x = pos.x, y = pos.y, w = 0, h = 0 } } end
local dialog, t0
local out = require("ffi/util").realpath(OUT)
local steps = {
    function()
        folder = Docs.folder()
        os.execute("rm -rf '" .. folder .. "'")
        require("util").makePath(folder)
        write(folder .. "/UniOS.md", (read(DIR .. "/../../doc/UniOS.md"):gsub("[^\n]*app:book[^\n]*\n", ""))) -- as version 95.1 to 95.6 left it, never touched
        t0 = os.clock()
        local done
        Docs.install(function() done = true log("installed", ("%.2f s"):format(os.clock() - t0)) end)
        check(not done, "installing goes on beside the rest")
    end,
    "wait", "wait", "wait", "wait", "wait", "wait", "wait", "wait", -- more pages come with every version
    function()
        check(read(folder .. "/.edition"), "all pages are there")
        check(read(folder .. "/UniOS.md"):find("Masih Zarafshan", 1, true), "an untouched main page is brought up to date")
        check(read(folder .. "/animator.md"), "a page")
        check(lfs.attributes(folder .. "/.edition"), "installed once")
        write(folder .. "/UniOS.md", read(folder .. "/UniOS.md") .. "\nmine\n")
        os.remove(folder .. "/.edition")
        write(folder .. "/dice.md", "x")
        Docs.open() -- also begins the unpacking
        check(opened and not lfs.attributes(folder .. "/.edition"), "a page that is there opens before the others are unpacked")
        took("while unpacking", "/docs/UniOS.md")
    end,
    "wait", "wait", "wait", "wait",
    function() -- who UniOS is by, in About and on its page, with the papers
        for _i, item in ipairs{ require("ui/elements/common_info_menu_table").about } do item.callback() end
        dialog = UIManager:getTopmostVisibleWidget()
        check(dialog.title:find("Masih Zarafshan", 1, true) and dialog.title:find("Affero GPL", 1, true), "About names masih, and KOReader")
        UIManager:forceRePaint()
        local high = dialog.movable.dimen.h
        check(high < require("device").screen:getHeight() / 2 or require("device").screen:getHeight() < 1500, "About fits above the keyboard: " .. high)
        shot("credit-about")
        dialog.buttons[1][1].callback()
        check(page and page.path:find("about.md$") and page.text:find("papers/endless-plane.pdf", 1, true), "About leads to the papers")
        check(lfs.attributes(folder .. "/papers/endless-plane.pdf"), "the paper is there")
    end,
    function()
        shot("credit-papers")
        page.window:close()
        opened = nil
        check(read(folder .. "/UniOS.md"):find("mine"), "the main page stays its owner's")
        t0 = os.clock()
        Docs.open()
        log("main page", ("%.2f s"):format(os.clock() - t0))
    end,
    "wait",
    function()
        shot("main")
        check(opened and opened:find("/docs/UniOS.md", 1, true), "the main page: " .. tostring(opened))
        check(page.view.moving, "the text burns")
        local b = page.view.list[1]
        local time, steps, between, pictures = require("ui/time"), 0, 0, 0
        local a, start = b.animation, time.now()
        local step, on, paint = a.step, a.between, a.paint
        function a:step() steps = steps + 1 step(self) end
        function a:between(part) if part > 0 then between = between + 1 end on(self, part) end
        function a:paint(...) pictures = pictures + 1 paint(self, ...) end
        fire_seen = function()
            a.step, a.between, a.paint = nil, nil, nil
            local gone = time.to_s(time.now() - start)
            log("the fire:", ("%.1f frames, %.1f pictures a second"):format(steps / gone, pictures / gone))
            check(math.abs(steps / gone - 24) < 3, "24 frames a second")
            check(between > 0, "and what lies between them")
        end
    end,
    "wait",
    function()
        fire_seen()
        page.view:scroll(page.view.list[1].h / 2)
    end,
    function()
        shot("half")
        local win = page.window.moved_to or page.window
        local edge = win.edge
        win.edge = nil -- as in a window that does not fill the screen
        win:refresh()
        UIManager:forceRePaint()
        check(not win._scroller, "in a small window the page itself scrolls, not the window")
        win.edge = edge
        win:refresh()
        page.view:scroll(0)
        -- in a small window, a program that was moved there and one that opens there; what is seen fills it and nothing is cut off
        require("apps/kos/windows").place(page.window, "float", { want = { x = 0, y = 0, w = 630, h = 540 } })
    end,
    function() small("moved") require("apps/kos/windows").place(page.window, "left") end,
    function() small("docked") page.window:close() require("apps/kos/appwindow").pending_target = { place = "float", shares = { x = 0, y = 0, w = 0.9, h = 0.25 } } Docs.open() end,
    "wait",
    function()
        small("opened")
        local win, first = page.window, page.view
        check(win.edge, "a window that opens small keeps its edge")
        win:build(first.width, first.height) -- a window may try another height and keep the first content
        first:paintTo(Screen.bb, first.dimen.x, first.dimen.y)
        check(page.view == first and #first.list > 1, "what is shown is the page")
        page.window:close()
        Docs.open()
    end,
    "wait",
    function()
        page:follow("README.md")
        check(page.title == "All pages", "a link: " .. page.title)
    end,
    function()
        shot("all")
        t0 = os.clock()
        page:follow("lookInside.md")
        log("a page", ("%.2f s"):format(os.clock() - t0), #page.view.list, "blocks")
    end,
    function()
        shot("page")
        page:follow("#source-code")
        check(page.at > 0, "a link to a heading")
        local fold
        for _i, b in ipairs(page.view.list) do fold = fold or b.fold and b end
        check(fold, "long code is one line")
        local total = page.view.total
        page.view:to(fold.y - 40)
        page.view:onDocTap(nil, { pos = { x = page.view.dimen.x + 60, y = page.view.dimen.y + fold.y - page.at + math.floor(fold.h / 2) } })
        check(page.view.total > total, "a tap opens it")
    end,
    function()
        shot("code")
        page:back()
        page:back()
        check(page.title == "All pages", "back: " .. page.title)
        -- a tap on a link in the text
        page:back()
        check(page.path:find("UniOS.md$"), "back to the first")
        local hit
        for _i, b in ipairs(page.view.list) do
            if b.html and b.html:find('README.md', 1, true) and not hit then
                hit = b
                page.view:to(b.y)
                page.window:refresh()
            end
        end
    end,
    function()
        local found
        for _i, b in ipairs(page.view.list) do if b.box and b.html and b.html:find("README.md", 1, true) and not found then
            for y = 2, b.h, 6 do for x = 2, page.view.inner, 12 do
                local link = b.box:getLinkByPosition({ x = x, y = y })
                if link and link.uri and link.uri:find("^README") and not found then found = { x = page.view.dimen.x + page.view.left + x, y = page.view.dimen.y + b.y - page.at + y } end
            end end
        end end
        check(found, "MuPDF knows the link")
        if found then page.view:onDocTap(nil, { pos = found }) check(page.title == "All pages", "a tap on a link: " .. page.title) end
        page.window:close()
        opened = nil
    end,
    function()
        -- a menu of buttons
        dialog = require("ui/widget/buttondialog"):new{ title = "t", buttons = { {{ text = "One", callback = function() end }}, {{ text = "Two", callback = require("apps/kos/dice").new or function() end }} } }
        UIManager:show(dialog)
        UIManager:forceRePaint()
        local b = dialog.buttontable:getButtonById("x") or dialog.buttontable.buttontable_layout and dialog.buttontable.buttontable_layout[1] or dialog.buttontable.layout and dialog.buttontable.layout[1] or dialog.layout[1][1]
        check(b and b.hold_callback, "a button of a menu can be held")
        if b then b:onHoldSelectButton(nil, hold{ x = b.dimen.x + b.dimen.w - 4, y = b.dimen.y + 4 }) end
    end,
    function()
        check(not UIManager:isWidgetShown(dialog), "the menu is gone")
        took("a menu made here", ".md")
        require("apps/kos/contextmenu").show{ title = "c", items = { { text = "x", callback = require("apps/kos/almanswers").draw or require("apps/kos/almglance").show } } }
        local menu = UIManager:getTopmostVisibleWidget()
        local b = menu.layout[1][1]
        b:onHoldSelectButton(nil, hold{ x = b.dimen.x + b.dimen.w - 4, y = b.dimen.y + 4 })
    end,
    function() took("what a context menu passes on", "alm") end,
    function()
        for id, want in pairs{ animator = "animator.md", dice = "diceForecast.md", files = "fileExplorer.md", focus = "program-focus.md", history = "filemanagerhistory", djai = "separateSong.md", gaze = "gazePoint.md" } do
            opened = nil
            Docs.openApp(require("apps/kos/appregistry").app(id) or { id = id })
            took("the page of " .. id, want)
        end
        -- every program leads somewhere
        for _i, app in ipairs(require("apps/kos/appregistry"):getApps()) do
            opened = nil
            local real = DocPage.open
            DocPage.open = function(path) opened = path end
            Docs.openApp(app)
            DocPage.open = real
            check(opened and lfs.attributes(opened), "a page for " .. app.id .. ": " .. tostring(opened))
        end
        opened, page = nil, nil
        -- KOReader's own menu
        local Touch = require("ui/widget/touchmenu")
        local closed
        Touch.onMenuHold({ closeMenu = function() closed = true end }, { text = "x", callback = require("apps/filemanager/filemanagerhistory").onShowHist })
        check(closed, "the menu closes")
    end,
    function()
        took("KOReader's own menu", "filemanagerhistory")
        -- a file from Files; every page can be laid out
        write(out .. "/odd.md", "```animation\n\n```\n```animation heat=99 formula=nothing\nسلام\nUniOS\n```\n| a |\n\n![none](none.png)\n\n<script>x</script> & <\n" .. ("w"):rep(4000) .. "\n```\n")
        require("apps/filemanager/filemanagerutil").openFile(require("apps/filemanager/filemanager").instance, out .. "/odd.md")
    end,
    "wait",
    function()
        check(opened == out .. "/odd.md", "a .md file opens here: " .. tostring(opened))
        shot("odd")
        if page then page.window:close() end
        local count, blocks, slow, which = 0, 0, 0, nil
        local Markdown = require("apps/kos/markdown")
        for f in lfs.dir(folder) do if f:find("%.md$") then
            local start = os.clock()
            local ok, b = pcall(Markdown.blocks, read(folder .. "/" .. f))
            check(ok, f .. ": " .. tostring(b))
            count, blocks = count + 1, blocks + (ok and #b or 0)
            if os.clock() - start > slow then slow, which = os.clock() - start, f end
        end end
        log(count, "pages", blocks, "blocks, slowest", which, ("%.2f s"):format(slow))
    end,
}
steps[#steps + 1] = function()
    log(("%d checks, %d failed"):format(n, failed))
    UIManager:quit(failed)
end
local function run(i)
    if not steps[i] then return end
    if steps[i] ~= "wait" then
        local ok, err = xpcall(steps[i], debug.traceback)
        if not ok then log("ERROR", "step " .. i, err) UIManager:quit(1) return end
    end
    UIManager:scheduleIn(0.6, function() run(i + 1) end)
end
run(1)
