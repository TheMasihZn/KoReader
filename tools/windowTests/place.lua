-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Rows counted from both ends (apps/kos/ui/place.lua) in the simulations: the buttons are the last thing on the screen, each with its icon.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Registry = require("apps/kos/appregistry")
local W = require("apps/kos/windows")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function find(widget, words, depth)
    if type(widget) ~= "table" or (depth or 0) > 16 then return end
    if widget.text == words and widget.callback then return widget end
    for i = 1, #widget do
        local hit = find(widget[i], words, (depth or 0) + 1)
        if hit then return hit end
    end
end
local function window() return W.list[#W.list] end
local function open(id)
    for _, a in ipairs(Registry:getApps()) do if a.id == id then Registry:launch(a, { force = true }) end end
end
--- Every button is there, has an icon and all its letters, and nothing but the edge is below the last row.
local function whole(name, words)
    local win = window()
    local places = win.placed and win.placed.places()
    check(places and places[-1], name .. ": a last row")
    if not places then return end
    local last = places[-1]
    check(last.y + last.h == win.content_height, ("%s: the last row ends at %d of %d"):format(name, last.y + last.h, win.content_height))
    for i, p in pairs(places) do
        check(p.y >= 0 and p.y + p.h <= win.content_height, name .. ": row " .. i .. " is on the screen")
        for j, q in pairs(places) do check(i == j or p.y + p.h <= q.y or q.y + q.h <= p.y, name .. ": rows " .. i .. " and " .. j) end
        if p.widget.isTruncated then check(not p.widget:isTruncated(), name .. ": row " .. i .. " is cut: " .. tostring(p.widget.text)) end
    end
    for _, w in ipairs(words) do
        local b = find(win, w)
        check(b, name .. ": button " .. w)
        if b then
            check(b.icon_file and b.icon_file:find("kos.menu", 1, true), name .. ": icon of " .. w)
            check(not (b.label_widget.isTruncated and b.label_widget:isTruncated()) and not b.did_truncation_tweaks, name .. ": all letters of " .. w)
        end
    end
end
local steps = {}
local function add(after, f) steps[#steps + 1] = { after, f } end
local FIVE = { "Play", "Step", "Reset", "Parameters", "LaTeX source" }
for _, id in ipairs{ "animator", "bodies", "dice", "pendulums", "lightlab", "dioderectifier", "music" } do
    add(1, function() open(id) end)
    add(1, function()
        whole(id, FIVE)
        for _ = 1, 40 do find(window(), "Step").callback() end
        whole(id .. " after steps", FIVE)
        shot(id)
        if find(window(), "Parameters").enabled then find(window(), "Parameters").callback() end
    end)
    add(1, function()
        if not find(window(), "Formulas") then -- this one has nothing to set
            find(window(), "Play").callback()
            return
        end
        whole(id .. " parameters", { "Play", "Step", "Reset", "Formulas", "LaTeX source" })
        shot(id .. "-parameters")
        find(window(), "Formulas").callback()
        find(window(), "Play").callback()
    end)
    add(1, function()
        whole(id .. " playing", { "Pause", "Step" })
        find(window(), "Pause").callback()
        window():close()
    end)
end
-- dice: own rolls are written down and taken back
add(1, function()
    open("dice")
    for _, face in ipairs{ "6", "6", "1" } do find(window(), face).callback() end
end)
add(1, function()
    local function said(text)
        for _, p in pairs(window().placed.places()) do if tostring(p.widget.text):find(text, 1, true) then return true end end
        for _ = 1, 3 do
            window().place_state.page = window().place_state.page + 1
            window():refresh()
            for _, p in pairs(window().placed.places()) do if tostring(p.widget.text):find(text, 1, true) then return true end end
        end
    end
    check(said("last 3 of 3"), "three own rolls")
    window().place_state.page = 1
    find(window(), "⌫").callback()
    check(said("last 2 of 2"), "one taken back")
    local f = io.open(require("datastorage"):getDataDir() .. "/dice.rolls")
    check(f and f:read("*a") == "661-", "the list is only added to")
    if f then f:close() end
    window():close()
end)
-- a low window: the controls are seen, the picture gives its place when it must
add(1, function() open("pendulums") end)
add(1, function() find(window(), "Parameters").callback() end)
add(1, function()
    local win, dp = window(), require("apps/kos/winstyle").dp
    for _, h in ipairs{ 260, 280, 400, 700 } do
        local y = win.build(win, math.min(win.content_width or 648, dp(320)), dp(h)).y
        local panel = y[2] or y[1]
        local count = 0
        for _, c in ipairs(panel.items) do if panel:seen(c) then count = count + 1 end end
        check(count > 0, "a control is seen at a height of " .. h)
        log("seen", count, "of", #panel.items, "height", h, y[2] and "with the picture" or "without")
    end
    win:refresh()
    find(win, "Formulas").callback()
    win:close()
end)
-- more rows than fit: the next display, the buttons stay
local AppWindow = require("apps/kos/appwindow")
add(1, function()
    local TextWidget, Font = require("ui/widget/textwidget"), require("ui/font")
    AppWindow:open{ title = "Rows", build = function(win, width)
        local y = {}
        for i = 1, 60 do y[i] = TextWidget:new{ text = "row " .. i, face = Font:getFace("infofont", 18) } end
        y[-1] = require("ui/widget/buttontable"):new{ width = width, show_parent = win, buttons = {{ { text = "Play", means = "play", callback = function() end }, { text = "پخش", means = true, callback = function() end } }} }
        return { y = y }
    end }
end)
add(1, function()
    local win = window()
    check(win.placed.displays > 1, "60 rows need more than one display")
    whole("rows", { "Play", "پخش" })
    shot("rows-1")
    local first = win.placed.places()
    win.place_state.page = win.placed.displays
    win:refresh()
    whole("rows, last display", { "Play" })
    check(win.placed.places()[60] and not first[60], "row 60 is on the last display")
    check(win.placed.places()[-1].y == first[-1].y, "the buttons did not move")
    shot("rows-2")
end)
local i = 0
local function next_step()
    i = i + 1
    if not steps[i] then
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    UIManager:scheduleIn(steps[i][1], function()
        local ok, err = xpcall(steps[i][2], debug.traceback)
        if not ok then check(false, err) end
        next_step()
    end)
end
next_step()
