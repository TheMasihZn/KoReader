-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What lies behind a keyboard over the windows is seen blurred, n % strong, and nothing of it is stored: see functions/keyboardBlur.function.
-- Measured too: what typing costs. SHOTS=1 draws the pictures of more strengths.
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local KbdPlace, KeyBlur, LensView = require("apps/kos/kbdplace"), require("apps/kos/keyblur"), require("apps/kos/lensview")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function ms(f) -- the processor's time, the mean of ten, the first one not counted
    f() UIManager:forceRePaint()
    local t = os.clock()
    for _ = 1, 10 do f() UIManager:forceRePaint() end
    return (os.clock() - t) * 100
end
-- how many of every ninth pixel under the keyboard differ from an earlier picture
local function changed(before)
    local count = 0
    for _, r in ipairs(KeyBlur.cells(KbdPlace.keyboard)) do
        for y = r.y, r.y + r.h - 1, 3 do for x = r.x, r.x + r.w - 1, 3 do
            local a, b = before:getPixel(x, y), Screen.bb:getPixel(x, y)
            if a.r ~= b.r or a.g ~= b.g or a.b ~= b.b then count = count + 1 end
        end end
    end
    before:free()
    return count
end

os.execute("mkdir -p '" .. OUT .. "/books'")
local f = io.open(OUT .. "/books/blur.txt", "w")
for i = 1, 300 do f:write("Line " .. i .. " of a long book, with enough words that it wraps at the edge of the page and shows its width.\n") end
f:close()
G_reader_settings:saveSetting("keyboard_mode", "split")
G_reader_settings:saveSetting("kos_truth_secret", { asked = 1 }) -- its question at the first start is not for this test
G_reader_settings:saveSetting("virtual_keyboard_enabled", true) -- this computer has real keys

local dialog
local steps = {
    function() require("apps/filemanager/filemanager").instance:openFile(OUT .. "/books/blur.txt") end,
    function() end, function() end, function() end,
    function()
        local stack = UIManager._window_stack
        for i = #stack, 1, -1 do -- "Documents will be rendered in color"
            if not stack[i].widget.covers_fullscreen and stack[i].widget.text then UIManager:close(stack[i].widget) end
        end
        dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end,
    function() end,
    function()
        check(KeyBlur.on() and KbdPlace.keyboard.glass, "the keyboard is glass")
        check(not LensView.enabled() and LensView.active() == nil, "nothing is bent or squeezed")
        check(LensView.clean == nil, "and there is no copy of the page")
        KeyBlur.set(37.125)
        KeyBlur.now = nil
        check(KeyBlur.strength() == 37.125, "any strength in between, and it is still there at the next start")
        check(KeyBlur.set("nonsense") == nil and KeyBlur.strength() == 37.125, "nonsense changes nothing")
        KeyBlur.set("250 %")
        check(KeyBlur.strength() == 100, "not more than 100")
    end,
}
local function look(mode, strength, measure)
    steps[#steps + 1] = function() KbdPlace.setMode(mode) KeyBlur.set(strength) end
    steps[#steps + 1] = function()
        shot(mode .. strength)
        if not measure then return end
        local keyboard = KbdPlace.keyboard
        local key = keyboard.layout[2] and keyboard.layout[2][3] or keyboard.layout[1][3]
        local before = Screen.bb:copy()
        local typing = ms(function() dialog:addTextToInput("x") end)
        local press = ms(function() key:invert(true) UIManager:forceRePaint() key:invert(false) end)
        check(changed(before) == 0, mode .. " " .. strength .. ": typing and pressing leave no trace behind the keys")
        before = Screen.bb:copy()
        key:invert(true)
        check(changed(before) > 0, mode .. " " .. strength .. ": a pressed key is seen")
        key:invert(false)
        before = Screen.bb:copy()
        local all = ms(function() UIManager:setDirty("all", "ui") end)
        check(changed(before) == 0, mode .. " " .. strength .. ": painted all again, it is the same picture")
        local t = os.clock()
        for _ = 1, 10 do for _, r in ipairs(KeyBlur.cells(keyboard)) do KeyBlur.paint(Screen.bb, r) end end
        local blur = (os.clock() - t) * 100
        keyboard.glass = false
        local paper, paper_all = ms(function() dialog:addTextToInput("x") end), ms(function() UIManager:setDirty("all", "ui") end)
        keyboard.glass = true
        UIManager:setDirty("all", "ui") UIManager:forceRePaint()
        log(string.format("%s %g %%: a letter %.1f ms (without glass %.1f), a key's highlight %.1f ms, everything %.1f ms (%.1f), of that the blur %.1f ms", mode, strength, typing, paper, press, all, paper_all, blur))
    end
end
if os.getenv("SHOTS") then for _, s in ipairs{ 0, 10, 25, 50, 75, 100 } do look("split", s) look("floating", s) end end
look("split", 12.5, true) look("split", 60, true) look("floating", 60, true) look("reach", 60, true)
-- where no key is: the page itself, and a touch there is for it
for _, lens in ipairs{ false, true } do for _, mode in ipairs{ "split", "apart", "floating", "reach" } do
    steps[#steps + 1] = function() KeyBlur.set(60) LensView.setEnabled(lens) KbdPlace.setMode(mode) end
    steps[#steps + 1] = function()
        local name, keyboard = mode .. (lens and " with the lens" or "") .. ": ", KbdPlace.keyboard
        shot("holes-" .. mode .. (lens and "-lens" or ""))
        for at = #UIManager._window_stack, 1, -1 do -- a question of UniOS's first start
            local w = UIManager._window_stack[at].widget
            if w ~= dialog and not w.covers_fullscreen and not w.is_keyboard and not w.toast then UIManager:close(w) end
        end
        UIManager:forceRePaint()
        local cells, box = KeyBlur.cells(keyboard), nil
        local page = require("ffi/blitbuffer").new(Screen:getWidth(), Screen:getHeight(), Screen.bb:getType())
        page:setInverse(Screen.bb:getInverse())
        for _, w in ipairs(UIManager._window_stack) do if w.widget ~= keyboard and not w.widget.toast then w.widget:paintTo(page, w.x, w.y) end end
        local all, same, keys, free, key = 0, 0, 0, nil, nil
        local map = LensView.active()
        for _half, r in pairs(keyboard.bent_halves or keyboard.halves_rect or { keyboard.placement_rect }) do
            box = { x = r.x, y = r.y, w = r.w, h = math.min(r.h, Screen:getHeight() - r.y) }
            for _, h in ipairs(KeyBlur.holes(box, cells)) do
                for y = math.ceil(h.y), h.y + h.h - 1, 3 do for x = math.ceil(h.x), h.x + h.w - 1, 3 do
                    if not (map and map:contains(x, y)) then
                        local a, b = page:getPixel(x, y), Screen.bb:getPixel(x, y)
                        all = all + 1
                        if a.r == b.r and a.b == b.b then same = same + 1 end
                        if h.w > 12 and h.h > 12 then free = { x = math.floor(h.x + h.w / 2), y = math.floor(h.y + h.h / 2) } end
                    end
                end end
            end
        end
        page:free()
        for _, c in ipairs(cells) do keys = keys + c.w * c.h end
        key = cells[2]
        log(name .. #cells .. " keys, free places " .. all .. " of them as the page " .. same)
        check(#cells > 20 and keys > 0, name .. "the keys are known")
        check(same >= all * 0.97, name .. "where no key is one sees the page: " .. same .. " of " .. all)
        local Geom, got = require("ui/geometry"), nil
        local handle = dialog.handleEvent
        dialog.handleEvent = function(_self, event) if event.handler == "onGesture" then got = event.args[1] end return true end
        local function touch(ges) got = nil ges.pos = Geom:new{ x = ges.pos.x, y = ges.pos.y, w = 0, h = 0 } UIManager:sendEvent(require("ui/event"):new("Gesture", ges)) return got ~= nil end
        if free and not (map and map:contains(free.x, free.y)) then
            check(touch{ ges = "tap", pos = free }, name .. "a tap there is for the window under it")
            check(touch{ ges = "pan", pos = { x = key.x + 5, y = key.y + 5 }, start_pos = Geom:new{ x = free.x, y = free.y }, relative = { x = 1, y = 1 } }
                and touch{ ges = "pan_release", pos = { x = key.x + 5, y = key.y + 5 } }, name .. "what began there stays with that window, also over a key")
        else log(name .. "no free place inside") end
        check(not touch{ ges = "hold_release", pos = { x = key.x + 5, y = key.y + 5 } }, name .. "a touch on a key is for the key")
        dialog.handleEvent = handle
    end
end end
steps[#steps + 1] = function() LensView.setEnabled(false) end
local run, runs, kept
for _, step in ipairs{
    function() KbdPlace.setMode("split") end,
    function()
        run, runs, kept = KeyBlur.run, 0, Screen.bb:copy()
        KeyBlur.run = function(...) runs = runs + 1 return run(...) end
        G_reader_settings:saveSetting("kos_blur", false)
        dialog:setInputText("x")
        local below, painted = UIManager._window_stack[1].widget, 0
        for _i, w in ipairs(UIManager._window_stack) do if w.widget.covers_fullscreen then below = w.widget end end
        local paint = below.paintTo
        below.paintTo = function(...) painted = painted + 1 return paint(...) end
        UIManager:setDirty("all", "ui") UIManager:forceRePaint()
        painted = 0
        dialog:addTextToInput("x") UIManager:forceRePaint()
        UIManager:setDirty(KbdPlace.keyboard, "ui") UIManager:forceRePaint()
        check(runs == 0, "the setting Blur is off: no blur is computed")
        check(painted == 0, "and the page under the keyboard is not painted for it")
        below.paintTo = nil
        shot("off")
        local r, colour = KeyBlur.cells(KbdPlace.keyboard)[2], require("apps/kos/winstyle").unmade()
        local plain, all = 0, 0
        for y = r.y + 2, r.y + r.h - 3, 5 do for x = r.x + 2, r.x + r.w - 3, 5 do
            local p = Screen.bb:getPixel(x, y)
            all = all + 1
            if math.abs(p.r - colour.r) < 2 and math.abs(p.g - colour.g) < 2 and math.abs(p.b - colour.b) < 2 then plain = plain + 1 end
        end end
        check(plain > all * 0.6, "one plain colour stands behind the keys: " .. plain .. " of " .. all)
        check(require("apps/kos/theme").json():find('"blur": false', 1, true), "Android and web pages are told")
        G_reader_settings:saveSetting("kos_blur", true)
        dialog:setInputText("") UIManager:setDirty("all", "ui") UIManager:forceRePaint()
        check(runs > 0 and changed(kept) < 400, "on again: the blur is back")
        KeyBlur.run = run
    end,
    function() LensView.setEnabled(true) end,
    function()
        check(KbdPlace.keyboard.glass and LensView.active(), "the lens can be switched on, and the keys stay glass")
        LensView.setEnabled(false)
    end,
    function()
        check(KbdPlace.keyboard.glass and not LensView.active(), "and off again")
        KbdPlace.setMode("docked")
    end,
    function() check(not KbdPlace.keyboard.glass, "docked: nothing is behind it, so it has paper") KbdPlace.setMode("split") end,
    function() UIManager:close(dialog) end,
    function() shot("closed") end,
} do steps[#steps + 1] = step end

local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(0) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then failed = failed + 1 log("ERROR step " .. i, err) end
    UIManager:scheduleIn(0.5, step)
end
step()
