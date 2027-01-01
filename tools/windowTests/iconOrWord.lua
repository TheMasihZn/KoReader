-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Buttons in windows of every width (masih, 2027-01-01): icon with word where a row has room, only icons where it has not; none is left out, no word is
-- cut, and a long press tells the word.
dofile(DIR .. "/pre.lua")
local Event, Geom = require("ui/event"), require("ui/geometry")
local Quantum = require("apps/kos/ui/quantum")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local Windows = require("apps/kos/windows")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function tables(w, depth, out)
    if type(w) ~= "table" or depth > 16 then return out end
    if w.buttons_layout and w.buttons then out[#out + 1] = w return out end
    for i = 1, #w do tables(w[i], depth + 1, out) end
    return out
end
local function send(kind, b)
    UIManager:sendEvent(Event:new("Gesture", { ges = kind, pos = Geom:new{ x = b.frame.dimen.x + 5, y = b.frame.dimen.y + 5, w = 0, h = 0 }, time = require("ui/time").now() }))
    UIManager:forceRePaint()
end
local seen = { icons = 0, words = 0, both = {} }
local list = {}
for _i, id in ipairs{ "pendulums", "dice", "energy", "music", "bodies", "lightlab", "dioderectifier", "animator" } do
    list[#list + 1] = function()
        local before = {}
        for _, w in ipairs(Windows.list) do before[w] = true end
        require("apps/kos/appregistry"):launch(require("apps/kos/appregistry").app(id), { new = true })
        local window
        for _, w in ipairs(Windows.list) do if not before[w] then window = w end end
        check(window, id .. " opens")
        if not window then return end
        local words
        local q = Quantum.rows(1)
        for _j, cells in ipairs{ math.floor(Screen:getWidth() / q), 12, 9, 7, 5, 4, 3 } do
            local w = math.min(Screen:getWidth(), cells * q)
            window = Windows.place(window, "float", { want = { x = 0, y = 60, w = w, h = math.floor(Screen:getHeight() * 0.7) } }) or window
            UIManager:forceRePaint()
            local found, count = {}, 0
            for _k, t in ipairs(tables(window, 0, {})) do
                for _l, row in ipairs(t.buttons_layout) do
                    local way
                    for _m, b in ipairs(row) do
                        count = count + 1
                        found[#found + 1] = b.text
                        local mine = b.told_by == "icon" and "icons" or "words"
                        check(not way or way == mine, id .. " " .. cells .. ": a row is one or the other, " .. b.text)
                        way = mine
                        seen[mine] = seen[mine] + 1
                        check(mine == "icons" or b.label_widget.isTruncated and not b.label_widget:isTruncated(), id .. " " .. cells .. ": a whole word, " .. b.text)
                        check(b.dimen.w >= q * (mine == "icons" and 0.79 or 0.7), id .. " " .. cells .. ": wide enough for a finger, " .. b.text)
                        local d = b.frame.dimen
                        check(d and d.x + d.w <= window.dimen.x + window.dimen.w + 1, id .. " " .. cells .. ": inside the window, " .. b.text)
                        if mine == "icons" and not seen.told then
                            seen.told = true
                            send("hold", b)
                            local top = UIManager._window_stack[#UIManager._window_stack].widget
                            check(top == b._told and top[1].text == b.text, "a long press tells the word")
                            Screen:shot(OUT .. "/" .. TAG .. "-told.png")
                            send("hold_release", b)
                            check(not b._told and UIManager._window_stack[#UIManager._window_stack].widget ~= top, "and it goes with the finger")
                        end
                    end
                end
            end
            table.sort(found)
            found = table.concat(found, "|")
            words = words or found
            check(found == words and count > 0, id .. " " .. cells .. ": every button is there")
            Screen:shot(OUT .. "/" .. TAG .. "-" .. id .. "-" .. cells .. ".png")
        end
        window:close()
    end
end
list[#list + 1] = function() check(seen.icons > 0 and seen.words > 0, "both ways were seen: " .. seen.words .. ", " .. seen.icons) end
local i = 0
local function go()
    i = i + 1
    if not list[i] then
        log(("%d checks, %d failed"):format(n, failed))
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    local ok, err = xpcall(list[i], debug.traceback)
    check(ok, tostring(err))
    UIManager:scheduleIn(0.3, go)
end
UIManager:scheduleIn(1, go)
UIManager:run()
