-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Checks for the Windows look (apps/kos/winstyle, wintaskbar, winstart, windesktop). Run by tools/corridor/test.lua,
or alone from the repository root:  luajit tools/corridor/winlook_test.lua
]]
local function run(check)
    package.path = "frontend/?.lua;" .. package.path
    local Style = require("apps/kos/winstyle")
    local Taskbar = require("apps/kos/wintaskbar")
    local Start = require("apps/kos/winstart")
    local Desktop = require("apps/kos/windesktop")

    local function settings(store)
        return {
            nilOrTrue = function(_, k) return store[k] == nil or store[k] == true end,
            readSetting = function(_, k) return store[k] end,
            saveSetting = function(_, k, v) store[k] = v end,
        }
    end

    -- on by default, off by setting; no settings at all (plain Lua) = off
    check(Style.enabled(settings{}) == true, "Windows look: on by default")
    check(Style.enabled(settings{ kos_win_look = false }) == false, "Windows look: can be switched off")

    -- pins: defaults until changed, then the saved list; the defaults stay untouched
    local s = settings{}
    local before = #Style.DEFAULTS.kos_win_taskbar
    check(Style.isPinned("kos_win_taskbar", "files", s), "Files is pinned by default")
    check(Style.togglePin("kos_win_taskbar", "canvas", s) == true and Style.isPinned("kos_win_taskbar", "canvas", s), "pin an app")
    check(Style.togglePin("kos_win_taskbar", "files", s) == false and not Style.isPinned("kos_win_taskbar", "files", s), "unpin an app")
    check(#Style.DEFAULTS.kos_win_taskbar == before, "default pins are not changed")

    local apps = { { id = "a" }, { id = "b" }, { id = "c" }, { id = "b" } }
    local picked = Style.pick(apps, { "c", "missing", "a" })
    check(#picked == 2 and picked[1].id == "c" and picked[2].id == "a", "pick keeps the order, skips missing apps")
    check(#Style.unique(apps) == 3, "an app listed twice is shown once")

    -- programs from Claude Code
    local Programs = require("apps/kos/claudeprograms")
    local list = Programs.parse("Dice\tPython\tproject:claude/dice\nFirefox\tLinux\tlinux:firefox\n\tWeb\tproject:claude/my-page\r\nBad\tWeb\tproject:claude/../x\nDice 2\tWeb\tproject:claude/dice\nbroken\n")
    check(#list == 2 and list[1].name == "dice" and list[1].label == "Dice" and list[1].project == "project:claude/dice", "Claude programs: parsed")
    check(list[2].label == "my-page", "Claude programs: without a label the folder name is shown")
    check(#Programs.parse(nil) == 0 and #Programs.apps() == 0, "Claude programs: none without the list")
    local mine = { { id = "files" }, { id = "claude.dice", tap_only = true } }
    local pins, seen = Programs.newPins(mine, { "files" }, {})
    check(#pins == 2 and pins[2] == "claude.dice" and #seen == 1, "Claude programs: a new one goes on the desktop")
    check(Programs.newPins(mine, { "files" }, seen) == nil, "Claude programs: one taken off the desktop stays off")

    -- window buttons: close always stays, one-tap float nearly always, the title keeps room to drag by
    local every = {}
    for _, name in ipairs(Style.CAPTION) do
        every[name] = not name:match("^zoom") or nil -- those are there only in the full screen with zoom
        local f = io.open("resources/icons/mdlight/kos.win." .. (Style.CAPTION_ICON[name] or name) .. ".svg", "r")
        check(f ~= nil, "icon of the window button " .. name)
        if f then f:close() end
    end
    for room = 130, 1300, 10 do
        local names, cell = Style.captionPlan(room, every)
        check(names[#names] == "close" and room - #names * cell >= 80, "window buttons at " .. room .. " dp")
        local full = " " .. table.concat(Style.captionPlan(room, { zoomfit = true, zoomout = true, zoomin = true, full = true, close = true }), " ") .. " "
        check(room < 170 or full:find(" full ", 1, true) ~= nil, "the way back from the full screen at " .. room .. " dp")
        check(room < 250 or full:find(" zoomout zoomin ", 1, true) ~= nil, "zoom at " .. room .. " dp")
        check(room < 260 or full:find(" zoomfit ", 1, true) ~= nil, "100 % at " .. room .. " dp")
        if room >= 210 then check(table.concat(names, " "):find("apps", 1, true) ~= nil, "the button for programs at " .. room .. " dp") check(table.concat(names, " "):find("float", 1, true) ~= nil, "float is shown at " .. room .. " dp") end
    end
    check(#Style.captionPlan(560, every) == 11 and #Style.captionPlan(560, { close = true, float = true }) == 2, "all buttons fit an unfolded phone")

    -- the area drawn last wins
    local hits = { { x = 0, y = 0, w = 100, h = 100, n = 1 }, { x = 10, y = 10, w = 20, h = 20, n = 2 } }
    check(Style.hitAt(hits, 15, 15).n == 2 and Style.hitAt(hits, 50, 50).n == 1 and Style.hitAt(hits, 100, 5) == nil, "hit test")

    -- wallpaper colours are bytes everywhere
    local ok = true
    for i = 0, 20 do for j = 0, 20 do for _, dark in ipairs{ true, false } do
        for _, v in ipairs{ Style.wallpaperAt(i / 20, j / 20, dark) } do ok = ok and v >= 0 and v <= 255 end
    end end end
    check(ok, "wallpaper colours stay within 0..255")

    -- taskbar: pinned first, running apps grouped, unknown windows kept
    local w1, w2, w3, w4 = { kos_app = { id = "b" } }, { kos_app = { id = "c" } }, { kos_app = { id = "b" } }, {}
    local e = Taskbar.entries({ { id = "a" }, { id = "b" } }, { w1, w2, w3, w4 }, apps)
    check(#e == 4 and e[2].id == "b" and #e[2].windows == 2 and e[3].id == "c" and not e[3].pinned and #e[4].windows == 1, "taskbar entries")
    local fit = Taskbar.fit(e, 3)
    check(#fit == 3 and fit[1].id == "b", "short of space: pinned apps without a window go first")
    check(#Taskbar.fit(e, 1) == 1 and #e == 4, "fit never exceeds the space and leaves its input alone")

    -- buttons never reach the tray, on any width
    ok = true
    for w = 200, 2400, 37 do for count = 0, 12 do
        local tray, cell = 180, 46
        local p = Taskbar.plan(w, cell, 2, count, tray)
        ok = ok and p.x >= 0 and p.shown <= count and (p.shown == 0 or p.x + (2 + p.shown) * cell <= w - tray)
    end end
    check(ok, "taskbar buttons stay off the tray")
    ok = true
    for w = 300, 2400, 37 do for count = 0, 12 do
        local tray, left, cell = 150, 104, 46 -- the back arrow and the voice stand at the left end
        local p = Taskbar.plan(w, cell, 2, count, tray, left)
        ok = ok and p.x >= left and (p.shown == 0 or p.x + (2 + p.shown) * cell <= w - tray)
    end end
    check(ok, "taskbar buttons stay off the back arrow and the voice too")
    check(Taskbar.plan(1000, 50, 2, 4, 200, 100).x == 350, "the group stays centred beside a left end that leaves room")
    check(Taskbar.plan(1000, 50, 2, 4, 200).x == 350, "the group is centred when there is room")

    -- nothing on the bar overlaps, on any width and scale; Start and some apps are always there
    ok = true
    for _, scale in ipairs{ 1, 1.51, 2.25, 2.64, 3.4 } do
        local q = math.ceil(40 * scale)
        for w = math.ceil(290 * scale), 2400, 31 do for count = 0, 12 do for _, on in ipairs{ true, false } do
            local l = Taskbar.layout(w, count, q, { arrow = true, voice = on, battery = on })
            local cell = l.cell
            ok = ok and l.left % q == 0 and l.tray % q == 0 -- whole cells of the grid
            local p = Taskbar.plan(w, cell, l.fixed, count, l.tray, l.left)
            ok = ok and p.x >= l.left and p.x + (l.fixed + p.shown) * cell <= w - l.tray and p.shown >= math.min(count, 1)
        end end end
    end
    check(ok, "the parts of the taskbar never overlap")
    local wide = Taskbar.layout(680, 5, 40, { arrow = true, voice = true, battery = true })
    check(wide.date and wide.status and wide.fixed == 2 and wide.left == 120 and wide.tray == 160, "an unfolded phone shows everything")

    local g = Start.grid(500, 400, 84, 80, 47)
    check(g.cols == 5 and g.rows == 5 and g.pages == 2, "Start grid")
    check(Start.grid(10, 10, 84, 80, 0).pages == 1, "Start grid: tiny and empty")

    -- Home: its parts never overlap and never leave the page, whatever its size
    ok = true
    for w = 280, 1400, 40 do for h = 100, 1400, 50 do for windows = 0, 1 do for _, hand in ipairs{ "right", "left", "both" } do
        local plan, parts = Desktop.plan(w, h, windows, 40, hand), {}
        for _, name in ipairs{ "windows", "controls" } do parts[#parts + 1] = plan[name] end
        for _, r in ipairs(plan.search) do parts[#parts + 1] = r end
        ok = ok and #plan.search == (hand == "both" and 2 or 1) and plan.programs.y + plan.programs.h <= h
            and (not plan.windows or plan.windows.y + plan.windows.h <= plan.programs.y)
        for i, a in ipairs(parts) do
            ok = ok and a.w % 40 == 0 and a.h % 40 == 0 and a.x % 40 == 0 and a.y % 40 == 0 -- on the lines of the grid, which begins in the upper left corner
            ok = ok and a.x >= 0 and a.y >= 0 and a.x + a.w <= w and a.y + a.h <= h
            for j = i + 1, #parts do
                local b = parts[j]
                ok = ok and (a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y)
            end
        end
    end end end end
    check(ok, "the parts of Home never overlap")
    local low = Desktop.plan(560, 200, 1, 40, "right")
    check(low.windows == nil and low.programs.h == 200, "a page of five rows is the programs' alone")
    local _low = Desktop.plan(560, 5 * 40, 1, 40, "right")
    check(_low.windows == nil and _low.programs.h == 200, "a page of five rows is the programs' alone")
    -- every program is on exactly one page, once per group, and no page is higher than its room
    local Grid = require("apps/kos/programgrid")
    ok = true
    for w = 90, 900, 45 do for h = 130, 900, 70 do
        local groups = {}
        for i, n in ipairs{ 9, 14, 1, 30, 7 } do groups[i] = { apps = {} } for j = 1, n do groups[i].apps[j] = j end end
        local seen = {}
        for _, page in ipairs((Grid.pages(groups, w, h, { cell_w = 80, cell_h = 80, head = 26, gap = 6 }))) do
            for _, part in ipairs(page) do
                local rows = math.ceil((part.last - part.first + 1) / math.floor(w / 80))
                ok = ok and part.y + 26 + rows * 80 <= h and part.first == (seen[part.group] or 0) + 1
                seen[part.group] = part.last
            end
        end
        for i, g in ipairs(groups) do ok = ok and seen[i] == #g.apps end
    end end
    check(ok, "the pages of the program list hold every program once")

    -- every tile is shipped, and its licence with it
    for _, name in ipairs{ "app.files", "app.windows", "app.gemma", "start", "search", "battery0", "battery10", "wifi_off", "close" } do
        local f = io.open("resources/icons/mdlight/kos.win." .. name .. ".svg", "r")
        check(f ~= nil, "icon kos.win." .. name .. " exists")
        if f then f:close() end
    end
    local f = io.open("resources/icons/FLUENT_LICENSE", "r")
    check(f ~= nil, "the licence of the Fluent icons is shipped")
    if f then f:close() end
end

if arg and arg[0] and arg[0]:find("winlook_test", 1, true) then
    local bad, n = 0, 0
    run(function(ok, msg) n = n + 1; if not ok then bad = bad + 1; print("FAIL: " .. msg) end end)
    print(("%d checks, %d failed"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
return run
