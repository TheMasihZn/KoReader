-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A theme is a list of colours: the program Themes, the colour picker worked with a finger, and what the screen shows of it.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Style, Theme, Sky = require("apps/kos/winstyle"), require("apps/kos/theme"), require("apps/kos/ui/sky")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function send(kind, x, y)
    UIManager:sendEvent(Event:new("Gesture", { ges = kind, pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, relative = { x = 0, y = 0 }, distance = 0,
        time = require("ui/time").now() }))
end
--- What the screen really shows at a place.
local function seen(x, y)
    local out = Sky.present(Screen.bb)
    local c = out:getPixel(math.floor(x), math.floor(y)):getColorRGB32()
    local rgb = { c.r, c.g, c.b }
    out:free()
    return rgb
end
local function near(a, b, by) for i = 1, 3 do if math.abs(a[i] - b[i]) > (by or 3) then return false end end return true end
local function say(c) return table.concat(c, " ") end
local function find(widget, depth)
    if type(widget) ~= "table" or depth > 14 then return end
    if widget.items and widget.specs then return widget end
    for i = 1, #widget do local hit = find(widget[i], depth + 1) if hit then return hit end end
end
local function panel() return find(UIManager:getTopmostVisibleWidget(), 0) end
local function item(key) for _, c in ipairs(panel().items) do if c.spec.key == key then return c end end end
local function patch(key)
    local p, c = panel(), item(key)
    return p.dimen.x + c.left + c.x + c.w / 2, p.dimen.y + c.top - p.offset + c.y + c.h / 2
end
local function tap(x, y) send("touch", x, y) send("tap", x, y) end
local picker
local function spot(name, u, v)
    local r, d = picker.places[name], picker.dimen
    return d.x + r.x + u * (r.w - 1), d.y + r.y + v * (r.h - 1)
end
local function button(text) -- a button of the topmost window, pressed
    local function look(w, depth)
        if type(w) ~= "table" or depth > 14 then return end
        if w.text == text and w.callback then return w end
        for i = 1, #w do local hit = look(w[i], depth + 1) if hit then return hit end end
    end
    local b = look(UIManager:getTopmostVisibleWidget(), 0)
    check(b, "there is a button " .. text)
    if b then b.callback() end
end
local steps = {
    function()
        check(Sky.active(), "the gradient is on")
        check(Style.dark() and Theme.current().id == "night", "dark is the default")
        for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do if a.id == "kosThemes" or a.id == "themes" then require("apps/kos/appregistry"):launch(a, { force = true }) end end
    end,
    function()
        shot("dark")
        check(panel(), "Themes opens")
        local rows = 0
        local function look(w, depth) if type(w) == "table" and depth < 16 then if w.places then for i, r in pairs(w.places()) do rows = rows + 1 log("row", i, r.y, r.h, w.dimen.h) end return end for i = 1, #w do look(w[i], depth + 1) end end end
        look(UIManager:getTopmostVisibleWidget(), 0)
        check(rows == 2, "the buttons are there too, on the same page: " .. rows)
        check(near(seen(patch("primary")), { 0x60, 0xcd, 0xff }, 0), "the patch is the colour itself: " .. say(seen(patch("primary"))))
        check(near(seen(patch("background")), { 0x0e, 0x1e, 0x42 }, 0), "also a dark one: " .. say(seen(patch("background"))))
        tap(patch("primary"))
    end,
    function()
        picker = UIManager:getTopmostVisibleWidget().picker
        check(picker, "a tap on the patch opens the picker")
        shot("picker")
        check(near(seen(spot("field", 0.004, 0.004)), { 255, 255, 255 }, 12), "white is white: " .. say(seen(spot("field", 0.004, 0.004))))
        check(near(seen(spot("field", 0.5, 0.995)), { 0, 0, 0 }, 12), "black is black: " .. say(seen(spot("field", 0.5, 0.995))))
        local x, y = spot("hue", 0.6, 0.5)
        send("touch", x, y)
        for i = 1, 6 do send("pan", spot("hue", 0.6 - 0.1 * i, 0.5)) end -- to red
        send("pan_release", spot("hue", 0, 0.5))
        send("touch", spot("field", 0.5, 0.5))
        send("pan", spot("field", 1, 0.2))
        send("pan", spot("field", 1.2, -0.4)) -- past the corner
        send("pan_release", spot("field", 1.2, -0.4))
        check(picker.value == "#ff0000", "dragged to pure red: " .. picker.value)
        check(Theme.current().colors.primary == "#ff0000", "the theme has it at once")
    end,
    function()
        shot("red")
        local c = Style.palette(true).accent
        check(near(Theme.seen(c, Theme.shown(true).middle, true), { 255, 30, 66 }, 6), "and all controls: " .. say(c))
        button("Standard colour")
        check(Theme.current().colors.primary == "#60cdff", "back to the standard colour")
        button("Done")
    end,
    function() check(not UIManager:getTopmostVisibleWidget().picker, "closed") tap(patch("background")) end,
    function()
        picker = UIManager:getTopmostVisibleWidget().picker
        picker:set("#2a0f1e")
    end,
    function()
        shot("wine")
        check(Style.dark(), "still a dark look")
        local edge = seen(1, 1)
        check(edge[1] > edge[2] + 5 and edge[1] > edge[3], "the whole screen has the new background: " .. say(seen(1, 1)))
        picker:set("#e8d9b5")
    end,
    function()
        check(not Style.dark(), "a light background makes the text dark")
        check(Theme.current().id == "night", "it is still the same theme")
        shot("light")
        picker:set("#0e1e42")
    end,
    function()
        check(Style.dark(), "and back")
        button("Done")
        Theme.reset("night")
        Theme.choose("day")
    end,
    function()
        check(not Style.dark() and Theme.current().id == "day", "the pale theme")
        UIManager:setDirty("all", "ui")
        shot("day")
        button("Add a theme")
        UIManager:getTopmostVisibleWidget():setInputText("Mine")
        button("Add")
    end,
    function()
        local id = Theme.current().id
        check(Theme.current().name == "Mine", "added by hand and used at once")
        Theme.setColor(id, "background", "#123b2a")
        Theme.setColor(id, "primary", "#123b2a")
        check(Style.dark() and Theme.current().id == id, "an own theme, now with a dark background")
        local c = Theme.shown(true)
        check(require("apps/kos/material").contrastRatio(c.primary, c.middle) >= 3, "a primary colour like the background is still seen")
        UIManager:broadcastEvent(Event:new("ToggleNightMode"))
        check(Theme.current().id == "day", "the switch Dark mode goes to the light theme")
        UIManager:broadcastEvent(Event:new("ToggleNightMode"))
        check(Theme.current().id == id, "and back to the own one")
        local f = io.open(require("datastorage"):getSettingsDir() .. "/theme.json")
        local json = f and require("json").decode(f:read("*a"))
        if f then f:close() end
        check(json and json.look == "dark" and json.dark.sky2 == "#123b2a", "written for the web programs and Android")
        check(json and json.motion == false, "they are told that nothing moves")
        UIManager:setDirty("all", "ui")
        shot("mine")
        local Info = require("ui/widget/infomessage"):new{ text = "The circle has the primary colour." }
        UIManager:show(Info) shot("notice") UIManager:close(Info)
        check(panel():value(item("theme")) == "Mine", "the controls show what is used now")
        check(table.concat(item("theme").spec.options, " "):find("Mine", 1, true), "its name is in the list of themes")
        button("Remove")
        button("Remove")
        check(Theme.current().id == "night", "removed: the first dark theme again")
        require("apps/kos/iconeditor").open{ title = "Characters", about = "" }
    end,
    function() shot("icons") end,
}
local function go(i)
    if not steps[i] then
        log(("%d checks, %d failed"):format(n, failed))
        return UIManager:quit(failed > 0 and 1 or 0)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL", "step " .. i .. ": " .. tostring(err)) return UIManager:quit(1) end
    UIManager:scheduleIn(0.7, function() go(i + 1) end)
end
go(1)
