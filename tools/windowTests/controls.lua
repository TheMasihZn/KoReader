-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The controls (apps/kos/ui/controls.lua) in the pendulum and slit programs, worked with a finger.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Style = require("apps/kos/winstyle")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function send(kind, x, y, from)
    UIManager:sendEvent(Event:new("Gesture", { ges = kind, pos = Geom:new{ x = x, y = y, w = 0, h = 0 },
        start_pos = from and Geom:new{ x = from[1], y = from[2], w = 0, h = 0 }, relative = { x = 0, y = 0 }, distance = 0,
        time = require("ui/time").now() }))
end
local function find(widget, depth) -- the panel of controls inside a window
    if type(widget) ~= "table" or depth > 14 then return end
    if widget.items and widget.specs then return widget end
    for i = 1, #widget do
        local hit = find(widget[i], depth + 1)
        if hit then return hit end
    end
end
local window, panel
local function item(key) for _, c in ipairs(panel.items) do if c.spec.key == key then return c end end end
--- A point of a control: fx, fy from 0 to 1.
local function point(key, fx, fy)
    local c = item(key)
    return panel.dimen.x + c.left + c.x + c.w * fx, panel.dimen.y + c.top - panel.offset + c.y + c.h * fy
end
local function drag(key, fx, fy, dx, dy, keep)
    local x, y = point(key, fx, fy)
    send("touch", x, y)
    for i = 1, 5 do send("pan", x + dx * i / 5, y + dy * i / 5, { x, y }) end
    if not keep then send("pan_release", x + dx, y + dy) end
    return x + dx, y + dy
end
local function tapValue(key)
    local c = item(key)
    send("touch", panel.dimen.x + c.value_x + 4, panel.dimen.y + c.value_y + c.line / 2)
    send("tap", panel.dimen.x + c.value_x + 4, panel.dimen.y + c.value_y + c.line / 2)
end
local function press(keys)
    for _, k in ipairs(keys) do
        for r = 0, 1 do
            local row = r == 0 and { "1", "2", "3", "4", "5", "6", "⌫" } or { "7", "8", "9", "0", ".", "−", "✓" }
            for i, name in ipairs(row) do
                if name == k and panel.editing then
                    local x, y, w, h = panel:padRect()
                    send("tap", panel.dimen.x + x + (i - 0.5) * w / 7, panel.dimen.y + y + (r + 0.5) * h / 2)
                    break
                end
            end
        end
    end
end
local function open(id)
    for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do
        if a.id == id then require("apps/kos/appregistry"):launch(a, { force = true }) end
    end
    window = require("apps/kos/windows").list[1]
end
local function button(text)
    local function look(w, depth)
        if type(w) ~= "table" or depth > 14 then return end
        if w.text == text and w.callback then return w end
        for i = 1, #w do local hit = look(w[i], depth + 1) if hit then return hit end end
    end
    local b = look(window, 0)
    check(b, "button " .. text)
    if b then b.callback() end
end
local function inside(name)
    for _, c in ipairs(panel.items) do
        check(c.left + c.x + c.w <= panel.width and c.left + c.box.w <= panel.width, name .. ": " .. c.spec.name .. " fits")
        for _, d in ipairs(panel.items) do
            check(c == d or c.left + c.box.w <= d.left or d.left + d.box.w <= c.left or c.top + c.box.h <= d.top or d.top + d.box.h <= c.top,
                name .. ": " .. c.spec.name .. " and " .. d.spec.name .. " do not lie on each other")
        end
    end
end
local cfg, x, y, held, done
local steps = {
    function() open("pendulums") end,
    function() button("Parameters") end,
    function()
        panel = find(window, 0)
        cfg = panel.state
        shot("pendulum")
        inside("pendulum")
        check(panel.dimen.h >= math.min(panel.full, Style.dp(150)), "the controls have room")
        x, y = drag("angle", 0.9, 0.5, 0, 0) -- a touch without movement is not a drag yet
        local cx, cy = point("angle", 0.5, 0.5)
        send("touch", cx, cy + Style.dp(25))
        send("pan", cx + Style.dp(18), cy + Style.dp(18), { cx, cy + Style.dp(25) })
        send("pan", cx + Style.dp(25), cy, { cx, cy + Style.dp(25) })
        send("pan_release", cx + Style.dp(25), cy)
        check(cfg.angle == 90, "a quarter turn of the hand is 90 degrees, not " .. cfg.angle)
        drag("n", 0.5, 0.5, 0, -Style.dp(44))
        check(cfg.n == 5, "the loop goes two further: " .. cfg.n)
        drag("n", 0.5, 0.5, 0, Style.dp(22) * 5)
        check(cfg.n == 12, "before the first comes the last: " .. cfg.n)
        cfg.n = 3
        local tx, ty = point("g", 0.5, 0.9)
        send("touch", tx, ty) send("tap", tx, ty)
        check(cfg.g == 1.62, "a tap on the faded line below Earth is the Moon: " .. cfg.g)
        tapValue("g")
        check(panel.editing == item("g"), "a tap on the bold number edits it")
        shot("typing")
        press{ "5", ".", "5", "✓" }
        check(cfg.g == 5.5 and not panel.editing, "typed 5.5: " .. cfg.g)
        shot("own")
        drag("g", 0.5, 0.5, 0, -Style.dp(22))
        check(cfg.g == 9.81, "after the own value comes Earth: " .. cfg.g)
        tapValue("angle")
        press{ "3", "0", "−", "✓" }
        check(cfg.angle == -30, "minus changes the sign: " .. cfg.angle)
        tapValue("angle")
        press{ "⌫", "✓" }
        check(cfg.angle == -30, "an empty text changes nothing: " .. cfg.angle)
        drag("length", 0.3, 0.4, Style.dp(30), 0)
        check(cfg.length > 1, "the arrow makes the rod longer: " .. cfg.length)
        tapValue("length")
        press{ "1", "✓" }
        button("Play")
    end,
    function() x, y = drag("length", 0.5, 0.4, 4, 0, true) held = cfg.length end, -- keeps holding while the picture moves
    function() end, function() end,
    function()
        check(panel.active == item("length") and item("length").zoom >= 1, "holding still makes it finer")
        shot("finer")
        send("pan", x + Style.dp(12), y, { x, y })
        check(cfg.length ~= held and math.abs(cfg.length / held - 1) < 0.25, "a small step: " .. held .. " to " .. cfg.length)
        send("pan_release", x + Style.dp(12), y)
        check(item("length").zoom == 0, "whole steps again after letting go")
        for _, g in ipairs{ 1.52e12, 0.01 } do cfg.g = g panel.changed("g") end
        cfg.g = 1.52e12 panel.changed("g")
    end,
    function() end,
    function()
        shot("blackhole")
        window.show_parent = window
        done = require("apps/kos/ui/loading").start(panel)
    end,
    function() shot("loading") end,
    function()
        check(panel._loading ~= nil, "loading goes on")
        local before = Screen.bb:getPixel(math.floor(panel.dimen.x + 5), math.floor(panel.dimen.y + 5)):getColorRGB32()
        done() done()
        UIManager:forceRePaint()
        check(panel._loading == nil and rawget(panel, "items") and before, "loading ends")
        shot("loaded")
        button("Formulas")
        shot("formulas")
        button("Pause")
        window:close(true)
    end,
    function() open("lightlab") end,
    function() button("Parameters") end,
    function()
        panel = find(window, 0)
        cfg = panel.state
        inside("slits")
        for _ = 1, 5 do button("Step") end
        G_reader_settings:saveSetting("night_mode", false)
        shot("slits")
        local high = panel.max_height
        panel:setWidth(panel.width, math.floor(panel.full * 0.6)) -- too low for all of them
        do
            local px, py = panel.dimen.x + 3, panel.dimen.y + panel.dimen.h * 0.8
            send("touch", px, py) send("pan", px, 8, { px, py }) send("pan_release", px, 8)
            check(panel.offset == panel.full - panel.height, "the controls scroll: " .. panel.offset .. " of " .. panel.full - panel.height)
            shot("scrolled")
            panel.offset = 0
            panel:setWidth(panel.width, high)
        end
        local before = cfg.wavelength_nm
        drag("wavelength_nm", 0.5, 0.3, -10 * Style.dp(8), 0)
        check(cfg.wavelength_nm == before + 50, "ten steps of the ruler: " .. cfg.wavelength_nm)
        cfg.width_um = 50 panel.changed("width_um")
        check(cfg.separation_um == 50, "a wide slit pushes the other")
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
    UIManager:scheduleIn(0.5, step)
end
step()
