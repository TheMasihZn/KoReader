-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Handwriting: characters written with a finger become the font of UniOS (apps/kos/handletters.lua, plugins/handwriting.koplugin).
dofile(DIR .. "/pre.lua")
local U = require("ui/uimanager")
local Dev = require("device") local Screen = Dev.screen
local det, time, Event = Dev.input.gesture_detector, require("ui/time"), require("ui/event")
local H, Slots, Font = require("apps/kos/handletters"), require("apps/kos/handslots").slots, require("ui/font")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) U:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function look(w, want, depth)
    if type(w) ~= "table" or (depth or 0) > 14 then return end
    if want(w) then return w end
    for i = 1, #w do local hit = look(w[i], want, (depth or 0) + 1) if hit then return hit end end
end
local window
local function board() return look(window, function(w) return w.on_stroke and w.slot end) end
local function press(text)
    local b = look(window, function(w) return w.text == text and w.callback end)
    check(b and b.enabled ~= false, "button " .. text)
    if b then b.callback() end
end
local tev = { slot = 0 }
local function touch(x, y, up)
    tev.id, tev.x, tev.y, tev.timev = up and -1 or 1, math.floor(x + 0.5), math.floor(y + 0.5), time.now()
    for _, g in ipairs(det:feedEvent{ tev }) do U:sendEvent(Event:new("Gesture", det:adjustGesCoordinate(g))) end
end
local function stroke(points)
    local b = board()
    for i, q in ipairs(points) do touch(b.dimen.x + (q[1] + 15) * b.k, b.dimen.y + (q[2] + 100) * b.k) if i == #points then touch(b.dimen.x + (q[1] + 15) * b.k, b.dimen.y + (q[2] + 100) * b.k, true) end end
end
local first, height
local steps = {
    function()
        local Reg = require("apps/kos/appregistry")
        Reg:launch(Reg.app("handwriting"), { force = true })
        window = require("apps/kos/windows").list[1]
        check(board() and board().slot.k == Slots[1].k, "it begins with the first character")
        first = Font.fontmap.cfont
        shot("empty")
        height = board().dimen.y + board().dimen.h
    end,
    function() stroke{ { 30, -60 }, { 45, -48 }, { 60, -34 }, { 45, -20 }, { 30, -8 } } end,
    function() stroke{ { 60, -60 }, { 75, -48 }, { 90, -34 }, { 75, -20 }, { 60, -8 } } end,
    function()
        local L = H.letters()
        check(#L:raw("u2234") == 2, "two strokes are kept: " .. #L:raw("u2234"))
        check(board().dimen.y + board().dimen.h == height, "the board stands still between two strokes")
        shot("written")
        press("Next")
        check(board().slot.k == Slots[2].k, "the next one")
        press("Previous")
        press("Undo")
        check(#L:raw("u2234") == 1, "one stroke taken back")
    end,
    function() stroke{ { 60, -60 }, { 75, -48 }, { 90, -34 }, { 75, -20 }, { 60, -8 } } end,
    function() -- the rest by another hand than the font's
        local L = H.letters()
        for i, s in ipairs(Slots) do if i > 1 and s.g ~= "capital" then
            local raw = {}
            for j, d in ipairs(s.d) do raw[j] = H.curve(d) for _, q in ipairs(raw[j]) do q[2] = q[2] * 1.08 + 2 * math.sin(q[1] / 7) end end
            L:write(s.k, raw)
        end end
        local clock = os.clock()
        H.sync()
        log(("the font: %.2f s"):format(os.clock() - clock))
        check(Font.fontmap.cfont ~= first and Font.fontmap.cfont:find("UniOSMyHand"), "UniOS writes with it: " .. tostring(Font.fontmap.cfont))
        local old = Font:getFace("cfont", 17) -- kept by a widget, while more letters are written
        for i = 1, 3 do L:write("u0061", { { { 0, -50 }, { 10 * i, 0 } } }) H.sync() end
        local bold = Font:getAdjustedFace(old, true)
        check(bold and bold.realname == Font.fontmap.tfont, "the bold of a face whose file is gone")
        window:refresh()
    end,
    function() shot("own-font") press("All") shot("all") end,
    function() end,
    function() end,
    function()
        local I = require("apps/kos/iconfont")
        check(I.char("letter.پ") and I.char("letter.∴") and not I.char("letter.A"), "every written letter has its icon and address")
        U:show(require("ui/widget/infomessage"):new{ text = "سلام مسیح، پژوهش هیچ چای گرگ ققنوس ۱۲۳\nlim t→∞ t=t ∴ t=∞ ∴ ∞=t=0\n" .. (I.char("letter.پ") or "") .. (I.char("letter.∴") or "") })
        shot("text")
        local L = H.letters()
        for _, s in ipairs(Slots) do if L:get(s.k) then L:clear(s.k) end end
        H.sync()
        check(L:count() == 0, "all cleared")
        local good, dir = H.files(), require("datastorage"):getDataDir() .. "/icons/"
        local function copy(from, to, cut) local f = io.open(from, "rb") local d = f:read("*a") f:close() f = io.open(to, "wb") f:write(cut and ("\0"):rep(#d) or d) f:close() end
        local f = io.open(dir .. "myHand.mark", "rb") local mark = f:read("*a"):match("\n(.*)$") f:close()
        copy(good.Regular, dir .. "UniOSMyHand-90-Regular.ttf") copy(good.Bold, dir .. "UniOSMyHand-90-Bold.ttf", true)
        f = io.open(dir .. "myHand.mark", "wb") f:write("90\n", mark) f:close()
        Font:useHand()
        check(Font.fontmap.cfont:find("UniOSHand%-Regular") and Font:getFace("tfont", 19), "a damaged file is not used: " .. Font.fontmap.cfont)
        H.sync()
        check(Font.fontmap.cfont:find("UniOSMyHand%-91"), "and is made again: " .. Font.fontmap.cfont)
        window:refresh()
    end,
    function() shot("cleared") log(("%d checks, %d failed"):format(n, failed)) U:quit(failed) end,
}
local function run(i)
    if not steps[i] then return end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("FAIL", tostring(err)) return U:quit(1) end
    U:scheduleIn(0.7, function() run(i + 1) end)
end
run(1)
