-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Checks for Files in the Windows look (apps/kos/winexplorer). Run by tools/corridor/test.lua,
or alone from the repository root:  luajit tools/corridor/winexplorer_test.lua
]]
local function run(check)
    package.path = "frontend/?.lua;" .. package.path
    local X = require("apps/kos/winexplorer")

    -- back and forward
    local nav = { back = {}, fwd = {} }
    for _, p in ipairs{ "/a", "/a/b", "/a/b", "/a/b/c" } do X.visit(nav, p) end
    check(#nav.back == 2 and nav.cur == "/a/b/c", "a folder shown again is not a new step")
    check(X.step(nav, "back") == "/a/b", "back")
    X.visit(nav, "/a/b") -- FileChooser reports the folder we have just gone to
    check(#nav.fwd == 1, "going back keeps the way forward")
    check(X.step(nav, "fwd") == "/a/b/c" and #nav.back == 2, "forward")
    X.step(nav, "back")
    X.visit(nav, "/z")
    check(#nav.fwd == 0 and X.step(nav, "fwd") == nil, "a new folder ends the way forward")
    check(X.step(nav, "back") == "/a/b" and X.step(nav, "back") == "/a" and X.step(nav, "back") == nil, "back to the start")

    -- file kinds, each with an icon
    for name, want in pairs{ ["a.PDF"] = "pdf", ["x.tar.gz"] = "archive", ["b.epub"] = "book", ["n.md"] = "text", ["noext"] = "other",
            [".hidden"] = "other", ["/d.x/file"] = "other", ["s.mp3"] = "audio", ["v.mkv"] = "video", ["p.jpeg"] = "image", ["m.lua"] = "code" } do
        local kind = X.kind(name)
        check(kind == want, name .. " is " .. want .. ", got " .. tostring(kind))
        local f = io.open("resources/icons/mdlight/kos.win.file." .. kind .. ".svg", "r")
        check(f ~= nil, "icon of " .. kind)
        if f then f:close() end
    end
    check(select(2, X.kind("a.pdf")) == "PDF", "the type column shows the extension")

    -- layout
    check(X.paneWidth(600, 720) > 0, "an unfolded phone has the left pane")
    check(X.isShort(250) and not X.isShort(600) and X.paneWidth(600, 250) == 0, "a low window keeps its space for the list")
    check(X.paneWidth(600, 1540) == 0 and X.paneWidth(300, 770) == 0, "a folded one hasn't")
    for w = 240, 1300, 20 do
        local c = X.columns(w)
        check(w - c.date - c.type - c.size >= 150, "room for the name at " .. w .. " dp")
    end
    check(X.columns(176).size == 0 and X.columns(300).size == 80, "a tiny window has names only")
    check(X.firstSegment({ 50, 50, 50 }, 200, 20) == 1, "a short path is shown whole")
    check(X.firstSegment({ 50, 50, 50 }, 125, 20) == 2, "a long one loses its start")
    check(X.firstSegment({ 50, 50, 500 }, 100, 20) == 3, "the current folder is always shown")
end

if arg and arg[0] and arg[0]:find("winexplorer_test", 1, true) then
    local bad, n = 0, 0
    run(function(ok, msg) n = n + 1; if not ok then bad = bad + 1; print("FAIL: " .. msg) end end)
    print(("%d checks, %d failed"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
return run
