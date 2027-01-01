-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A page keeps its last picture (apps/kos/ui/kept.lua): closing what lay over it copies it, pixel for pixel as painted anew; what changed
-- meanwhile is painted; with live updating off it is marked in one colour until somebody touches the screen.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Geom, ffi = require("ui/geometry"), require("ffi")
require("apps/kos/scaling").install(Device)
local Kept = require("apps/kos/ui/kept")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
-- pure
local m = {}
Kept.add(m, { x = 0, y = 0, w = 10, h = 10 }) Kept.add(m, { x = 2, y = 2, w = 3, h = 3 })
check(#m == 1, "what is covered is not added")
Kept.add(m, { x = 0, y = 0, w = 20, h = 20 })
check(#m == 1 and m[1].w == 20, "the larger one stays")
for i = 1, 30 do Kept.add(m, { x = 30 * i, y = 0, w = 5, h = 5 }) end
check(#m <= 24, "the map stays small")
check(Kept.owner({ { x = 0, y = 0, w = 100, h = 100 } }, { x = 5, y = 5, w = 10, h = 10 }) and not Kept.owner({ { x = 0, y = 0, w = 100, h = 100 } }, { x = 95, y = 5, w = 10, h = 10 }), "who painted it")

local S = Device.screen
local function picture() local bb = S.bb return ffi.string(bb.data, tonumber(bb.stride) * bb:getHeight()) end
local function pixel(x, y) return tostring(S.bb:getPixel(x, y):getColorRGB32()) .. ":" .. S.bb:getPixel(x, y):getColorRGB32().r end
local function all() UIManager:setDirty("all", "ui") UIManager:_repaint() end
local counted
local function watch(w) local f = w.paintTo counted = 0 w.paintTo = function(...) counted = counted + 1 return f(...) end return function() w.paintTo = nil end end
local function page() for i = #UIManager._window_stack, 1, -1 do local w = UIManager._window_stack[i].widget if w.covers_fullscreen then return w end end end
local was, box
local Question = require("ui/widget/confirmbox")
local steps, i = {}, 0
local function step(fn, wait) steps[#steps + 1] = { fn, wait or 0.05 } end
local function go() i = i + 1 if not steps[i] then log(n .. " checks, " .. failed .. " failed") UIManager:quit(failed == 0 and 0 or 1) return end local ok, err = xpcall(steps[i][1], debug.traceback) check(ok, tostring(err)) UIManager:scheduleIn(steps[i][2], go) end
local Registry = require("apps/kos/appregistry")
local function over(name)
    local box, was, undo, w
    step(function() w = page() check(w, name .. ": a page") all() was = picture() box = Question:new{ text = "A question" } UIManager:show(box) UIManager:_repaint() check(picture() ~= was, name .. ": the question is seen") end)
    step(function() undo = watch(w) UIManager:close(box) UIManager:_repaint() check(counted == 0, name .. ": closing paints nothing: " .. counted) check(picture() == was, name .. ": the same pixels") undo() end, 1.6)
    step(function() check(picture() == was or Kept.late > 0, name .. ": also after the second look") end)
    -- the page changes while the question lies over it
    step(function() box = Question:new{ text = "A question" } UIManager:show(box) UIManager:_repaint() undo = watch(w) UIManager:setDirty(w, "ui") UIManager:close(box) UIManager:_repaint() check(counted >= 1, name .. ": a changed page is painted") undo() end)
    -- painted straight on the screen, under no window: the picture doesn't have it
    step(function() box = Question:new{ text = "A question" } UIManager:show(box) UIManager:_repaint() UIManager:setDirty(nil, "ui", Geom:new{ x = 0, y = 0, w = 9, h = 9 }) undo = watch(w) UIManager:close(box) UIManager:_repaint() check(counted == 1, name .. ": painted beside the question: " .. counted) undo() end)
    -- in the question: the page doesn't care
    step(function() box = Question:new{ text = "A question" } UIManager:show(box) UIManager:_repaint() local d = box.movable.dimen UIManager:setDirty(nil, "ui", Geom:new{ x = math.floor(S:getWidth() / 2), y = math.floor(S:getHeight() / 2), w = 4, h = 4 }) undo = watch(w) UIManager:close(box) UIManager:_repaint() check(d.x > 0 and counted == 0, name .. ": painted inside the question: " .. counted) undo() end, 1.6)
end
step(function() end, 3)
over("Home")
step(function() Registry:launch(Registry.app("settings")) end, 1)
over("Settings")
-- live updating off: a changed part is marked, a touch paints it
step(function()
    G_reader_settings:saveSetting(Kept.LIVE_KEY, false)
    local w = page()
    all()
    local undo = watch(w)
    local touched = Kept.touched
    Kept.long_ago()
    local r = Geom:new{ x = 40, y = 300, w = 60, h = 30 }
    local before = pixel(20, 290)
    UIManager:setDirty(w, "ui", r) UIManager:_repaint()
    check(counted == 0, "off: not painted")
    local c = pixel(41, 301)
    check(c == pixel(99, 329) and c == pixel(70, 315) and pixel(20, 290) == before, "off: the part has one colour")
    touched(UIManager) UIManager:_repaint()
    check(counted == 1, "a touch paints it: " .. counted)
    undo()
    G_reader_settings:delSetting(Kept.LIVE_KEY)
end)
-- a page that changes by itself under a question: both stay whole (broken in 97.4: the page without darkness lay where the question stood)
step(function() box = Question:new{ text = "A question" } UIManager:show(box) UIManager:_repaint() UIManager:setDirty(page(), "ui") UIManager:_repaint() was = picture() all() local now = picture() check(was == now, "a page changed under a question") UIManager:close(box) UIManager:_repaint() end, 1.3)
-- opening a program again: its last picture stands there at once
step(function() require("apps/kos/lastframe").install() all() was = picture() local W = require("apps/kos/windows") local win = W.list[#W.list] win = win.moved_to or win win.title_bar.on_close() UIManager:_repaint() check(page() and #W.list == 0, "closed: " .. #W.list) check(picture() ~= was, "Home is seen") end, 1)
step(function()
    local LastFrame = require("apps/kos/lastframe")
    local home = picture()
    local clock = os.clock()
    check(LastFrame.again("settings"), "a picture is there")
    log(("its picture %.1f ms"):format((os.clock() - clock) * 1000))
    local bb = S.bb
    local differ = 0
    for y = bb.h - 434, bb.h - 124, 7 do for x = 70, bb.w - 40, 7 do -- windows stand at the bottom
        local o = (y * tonumber(bb.stride) + x * 4) + 1
        if was:sub(o, o + 2) ~= ffi.string(ffi.cast("uint8_t *", bb.data) + o - 1, 3) then differ = differ + 1 end
    end end
    check(differ == 0, "it is the picture that was closed: " .. differ .. " places differ")
    UIManager:_repaint()
    check(picture() == home, "no window came: Home is seen again")
    clock = os.clock()
    Registry:launch(Registry.app("settings")) UIManager:_repaint()
    log(("the program itself %.1f ms"):format((os.clock() - clock) * 1000))
    check(#require("apps/kos/windows").list == 1, "the program is open")
end, 1)
step(function() check(Kept.shown >= 4, "pictures shown: " .. Kept.shown) log("shown", Kept.shown, "painted", Kept.painted, "late", Kept.late) end)
UIManager:scheduleIn(1, go)
