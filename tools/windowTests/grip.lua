-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The handle over the keys: dragged straight up, down and sideways, slowly and quickly, the keyboard follows and stays there.
-- The gestures are made by the real detector from touches, because the first pan comes only 35 dp after the start, beside the low strip.
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen = Device.screen
local time = require("ui/time")
local KbdPlace = require("apps/kos/kbdplace")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local dialog
local clock = time.s(1000)
--- One finger along the points, `ms` for each step of about 12 dp.
local function finger(ms, ...)
    local detector, points = Device.input.gesture_detector, { ... }
    local x, y = points[1][1], points[1][2]
    local touch = { slot = 0 } -- the detector keeps this one and looks at it again
    local function at(id)
        clock = clock + time.ms(ms)
        touch.id, touch.x, touch.y, touch.timev = id, x, y, clock
        for _, ges in ipairs(detector:feedEvent({ touch }) or {}) do
            UIManager:sendEvent(require("ui/event"):new("Gesture", ges))
        end
    end
    at(1)
    for i = 2, #points do
        local fx, fy, tx, ty = x, y, points[i][1], points[i][2]
        local steps = math.max(1, math.ceil(math.max(math.abs(tx - fx), math.abs(ty - fy)) / Screen:scaleByDPI(12)))
        for k = 1, steps do
            x, y = math.floor(fx + (tx - fx) * k / steps), math.floor(fy + (ty - fy) * k / steps)
            at(1)
        end
    end
    at(-1)
    clock = clock + time.s(3)
end
local function place() local r = KbdPlace.keyboard.float_rect return r.x, r.y, r end
local function grip() local x, y = place() return x + Screen:scaleByDPI(16), y + Screen:scaleByDPI(18) end
local function drag(what, ms, dx, dy)
    return function()
        local x, y, r = place()
        local gx, gy = grip()
        finger(ms, { gx, gy }, { gx + dx, gy + dy })
        UIManager:forceRePaint()
        local wx = KbdPlace.clamp(x + dx, 0, Screen:getWidth() - r.w)
        local wy = KbdPlace.clamp(y + dy, 0, Screen:getHeight() - r.h)
        local nx, ny = place()
        check(math.abs(nx - wx) <= 2 and math.abs(ny - wy) <= 2, ("%s: from %d,%d to %d,%d, wanted %d,%d"):format(what, x, y, nx, ny, wx, wy))
        check(not KbdPlace.keyboard.drag and not KbdPlace.keyboard.float_live, what .. ": the finger is gone, nothing is held")
    end
end
local d = Screen:scaleByDPI(90)
local steps = {
    function()
        G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- this computer has real keys
        KbdPlace.setMode("floating")
        dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end,
    function() end,
    drag("straight up", 60, 0, -d), function() end,
    drag("up again", 60, 0, -d), function() end,
    drag("straight down", 60, 0, d), function() end,
    drag("sideways", 60, Screen:scaleByDPI(40), 0), function() end,
    drag("quickly up", 8, 0, -d), function() end,
    function() -- a finger that began on the keys, or beside them, does not take the keyboard along
        local x, y, r = place()
        finger(60, { x + r.w / 2, y + r.h * 0.6 }, { x + r.w / 2, y + r.h * 0.6 - d })
        finger(60, { x + r.w / 2, y - d }, { x + r.w / 2, y + Screen:scaleByDPI(18) })
        local nx, ny = place()
        check(nx == x and ny == y, "a drag from elsewhere leaves the keyboard where it is")
    end,
    function() UIManager:close(dialog) KbdPlace.setMode("docked") end,
}
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(0) end
    steps[i]()
    UIManager:scheduleIn(0.4, step)
end
step()
