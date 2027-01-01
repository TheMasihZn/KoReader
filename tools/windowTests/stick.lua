-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The red stick and the button that closes the keyboard: next to each other in every shape of the keyboard; a tap on the stick shows the
-- mouse pointer without the thumb area being on, a small push moves it, a second tap clicks, and it leaves nothing behind.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_keyboard_open", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local UIManager, Device, time = require("ui/uimanager"), require("device"), require("ui/time")
local Screen = Device.screen
local KbdPlace, Rest, P = require("apps/kos/kbdplace"), require("apps/kos/restkeyboard"), require("apps/kos/pointer")
local IL = require("apps/kos/inputlayer")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen.bb:writePNG(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local touch = { slot = 0 }
local function at(x, y, up)
    touch.id, touch.x, touch.y, touch.timev = up and -1 or 1, math.floor(x), math.floor(y), time.now()
    for _, g in ipairs(Device.input.gesture_detector:feedEvent({ touch }) or {}) do UIManager:sendEvent(require("ui/event"):new("Gesture", g)) end
end
local function copy() local b = Screen.bb:copy() return b end
local function differ(a, b, r)
    local d = 0
    for y = math.max(0, r.y), math.min(Screen:getHeight() - 1, r.y + r.h) do for x = math.max(0, r.x), math.min(Screen:getWidth() - 1, r.x + r.w) do
        if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then d = d + 1 end end end
    return d
end
local function middle(r) return r.x + r.w / 2, r.y + r.h / 2 end
local function closeOf(kb)
    local st, below = kb:_stickRect()
    if below then return below end
    if kb.close_key and kb.stick_cap ~= nil and KbdPlace.mode() ~= "reach" then return kb.close_key.dimen or kb.close_key[1].dimen end
    for _, row in ipairs(kb.layout) do for _, k in ipairs(row) do if k.label == "✕" then return k.dimen end end end
    return st and nil
end
local steps, clean, taps, place, way = {}, nil, 0, nil, 0
if os.getenv("LENS") then G_reader_settings:saveSetting("keyboard_lens", true) end
local tap = IL.tap
IL.tap = function(x, y, who) taps = taps + 1 log("click", x, y) return true end -- luacheck: ignore
local function add(f) steps[#steps + 1] = f end
add(function() require("apps/kos/startpage").go() end)
add(function() end)
for mode in (os.getenv("MODES") or "docked split apart floating reach"):gmatch("%a+") do
    add(function() P.hide() KbdPlace.setMode(mode) end)
    add(function()
        local kb = KbdPlace.keyboard
        check(Rest.isUp() and kb and kb.visible, mode .. ": the keyboard is open")
        shot(mode)
        local st, cl = kb:_stickRect(), closeOf(kb)
        check(st and st.w > 0, mode .. ": the stick is there")
        check(cl and cl.w > 0, mode .. ": the button is there")
        if not (st and cl) then return end
        log(mode, "stick", st.x, st.y, st.w, st.h, "close", cl.x, cl.y, cl.w, cl.h)
        local q = kb.key_h * 0.75
        check(KbdPlace.tooClose(st, cl, q), mode .. ": they are neighbours")
        check(not KbdPlace.tooClose(st, cl, -2), mode .. ": not over each other")
        check(st.x >= 0 and st.x + st.w <= Screen:getWidth() and cl.x >= 0 and cl.x + cl.w <= Screen:getWidth() and cl.y + cl.h <= Screen:getHeight(), mode .. ": on the screen")
        clean, place, taps = copy(), P.get(), 0
        local x, y = middle(st)
        at(x, y) at(x + 1, y) at(x, y, true)
    end)
    add(function()
        UIManager:forceRePaint()
        local r = P.rect()
        check(r ~= nil, mode .. ": a tap on the stick shows the pointer")
        if not r then return end
        check(differ(clean, Screen.bb, r) > 20, mode .. ": and it is painted")
        check(taps == 0, mode .. ": that tap does not click")
        shot(mode .. "-pointer")
        place = P.get()
        local x, y = middle(KbdPlace.keyboard:_stickRect())
        way = place.x > Screen:getWidth() / 2 and -Screen:scaleByDPI(14) or Screen:scaleByDPI(14) -- less than a pan needs
        at(x, y) at(x + way, y)
    end)
    add(function()
        local p = P.get()
        check((p.x - place.x) * way > 0 and p.y == place.y, mode .. ": a small push moves it " .. place.x .. " > " .. p.x)
        local x, y = middle(KbdPlace.keyboard:_stickRect())
        at(x + way, y, true)
    end)
    add(function()
        place = P.get()
        local kb = KbdPlace.keyboard
        local painted, paint = 0, rawget(kb, "paintTo")
        kb.paintTo = function(...) painted = painted + 1 return getmetatable(kb).__index.paintTo(...) end
        local k = kb.placement_rect
        P.moveTo(k.x + 10, k.y + k.h - 40, "stick") UIManager:forceRePaint()
        check(differ(clean, Screen.bb, P.rect()) > 20, mode .. ": it is seen over the keyboard too")
        check(painted == 0, mode .. ": a move doesn't paint the keyboard again: " .. painted)
        kb.paintTo = paint
        P.moveTo(place.x, place.y, "stick")
        local x, y = middle(kb:_stickRect())
        at(x, y) at(x, y, true)
    end)
    add(function()
        check(P.get().x == place.x, mode .. ": it stands when the finger is gone")
        check(taps == 1, mode .. ": a tap clicks once: " .. taps)
        P.hide() UIManager:forceRePaint()
        check(differ(clean, Screen.bb, { x = 0, y = 0, w = Screen:getWidth(), h = math.floor(Screen:getHeight() / 2) }) == 0, mode .. ": nothing of it stays")
        local cl = closeOf(KbdPlace.keyboard)
        if cl then local x, y = middle(cl) at(x, y) at(x, y, true) end
    end)
    add(function() check(not Rest.isUp(), mode .. ": the button puts the keyboard away") if not Rest.isUp() then Rest.toggle() end end)
    add(function() end)
end
-- a text field: its keyboard goes, and the one that is always open doesn't come in its stead
local dialog
add(function() KbdPlace.setMode("docked")
    dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
    UIManager:show(dialog) dialog:onShowKeyboard() end)
add(function() shot("field") local kb = KbdPlace.keyboard check(kb and not kb.resting, "the field's keyboard")
    local cl = closeOf(kb) if cl then local x, y = middle(cl) at(x, y) at(x, y, true) end end)
add(function() shot("field-closed") check(not dialog:isKeyboardVisible() and not Rest.isUp(), "no keyboard is left") UIManager:close(dialog) IL.tap = tap end)
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(0) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) log(n .. " checks, " .. (failed + 1) .. " failed") return UIManager:quit(1) end
    UIManager:scheduleIn(0.6, step)
end
step()
