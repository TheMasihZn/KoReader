-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Simulations at the refresh rate of the screen (apps/kos/ui/pictures.lua): how many pictures, the same speed at any rate, only what changed is
-- painted and it looks as if all had been painted, nothing runs while it stands.
dofile(DIR .. "/pre.lua")
local Pictures = require("apps/kos/ui/pictures")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function look(w, want, depth)
    if type(w) ~= "table" or depth > 14 then return end
    if want(w) then return w end
    for i = 1, #w do local hit = look(w[i], want, depth + 1) if hit then return hit end end
end
-- The last step, from memory to this computer's screen, takes 10 to 25 ms without a graphics card and says nothing about a phone.
rawset(Screen, "_render", function() end)
local window, o
local SimWindow = require("apps/kos/simwindow")
local open_ = SimWindow.open
SimWindow.open = function(p) o = p return open_(p) end
local function open(id)
    os.remove(require("datastorage"):getSettingsDir() .. "/simulations/" .. id)
    for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do
        if a.id == id then require("apps/kos/appregistry"):launch(a, { force = true }) end
    end
    window = require("apps/kos/windows").list[1]
    UIManager:forceRePaint()
end
local function press(text)
    local b = look(window, function(w) return w.text == text and w.callback end, 0)
    check(b, "button " .. text)
    if b then b.callback() end
    UIManager:forceRePaint()
end
local function run(seconds) -- the loop of UniOS, without a finger
    local till = time.now() + time.s(seconds)
    while time.now() < till do
        local wait = UIManager:_checkTasks()
        UIManager:_repaint()
        local gap = wait and wait - time.now() or time.ms(5)
        if gap > 0 then require("ffi/util").usleep(math.min(gap, 5000)) end
    end
end
local function copy() local bb = Screen.bb:copy() return bb end
local function differ(a, b) -- the first pixel that is another one
    local count, first = 0, nil
    for y = 0, a:getHeight() - 1 do for x = 0, a:getWidth() - 1 do
        local p, q = a:getPixel(x, y):getColorRGB32(), b:getPixel(x, y):getColorRGB32()
        if p.r ~= q.r or p.g ~= q.g or p.b ~= q.b then count = count + 1 first = first or (x .. "," .. y) end
    end end
    return count, first
end
local function counted(seconds)
    local pictures, whole = 0, 0
    local scene, refresh = o.scene, window.refresh
    o.scene = function(s) pictures = pictures + 1 return scene(s) end
    window.refresh = function(w) whole = whole + 1 return refresh(w) end
    run(seconds)
    o.scene, window.refresh = scene, nil
    return pictures, whole
end
-- what has moved, in units of the simulation, and how much of it in a second
local PROGRAMS = {
    { "lightlab", function(s) return s.total end, 120 },
    { "bodies", function(s) return s.t / s.pace end, 12 },
    { "dice", function(s) return s.n end, 25 },
    { "dioderectifier" },
    { "energy", function(s) return s.t end, 1500 },
    { "pendulums", function(s) return s.t end, 1 },
}
local list = {}
for _i, p in ipairs(PROGRAMS) do
    list[#list + 1] = function()
        G_reader_settings:delSetting("kos_pictures")
        Pictures._hz = 60
        open(p[1])
        local sim
        local scene = o.scene
        o.scene = function(s) sim = s return scene(s) end
        press("Reset")
        press("Play")
        run(0.3)
        local before, t0 = p[2] and p[2](sim), time.now()
        local pictures, whole = counted(2)
        local gone = time.to_s(time.now() - t0)
        log(p[1], ("%.1f"):format(pictures / gone), "pictures a second,", whole, "of them the whole window")
        check(pictures / gone > 45, p[1] .. ": the screen's rate")
        check(whole <= 6, p[1] .. ": only what changes is painted")
        if p[2] then
            local speed = (p[2](sim) - before) / gone
            check(math.abs(speed / p[3] - 1) < 0.12, p[1] .. ": as fast as it should be, " .. speed .. " for " .. p[3])
        end
        press("Pause")
        press("Play") run(0.2)
        local light = copy() -- as it was painted piece by piece
        UIManager:setDirty("all", "ui") UIManager:forceRePaint()
        local count, first = differ(light, copy())
        check(count == 0, p[1] .. ": the same as painted whole, " .. count .. " pixels, first at " .. tostring(first))
        press("Pause")
        pictures = counted(0.4)
        check(pictures == 0, p[1] .. ": stands still")
        Pictures.choose(4)
        press("Play")
        before, t0 = p[2] and p[2](sim), time.now()
        pictures = counted(2)
        gone = time.to_s(time.now() - t0)
        check(pictures >= 6 and pictures <= 10, p[1] .. ": the user's own rate, " .. pictures)
        if p[2] then
            local speed = (p[2](sim) - before) / gone
            check(math.abs(speed / p[3] - 1) < 0.2, p[1] .. ": just as fast then, " .. speed .. " for " .. p[3])
        end
        Pictures.choose(nil)
        press("Pause")
        Screen:shot(OUT .. "/" .. TAG .. "-" .. p[1] .. ".png")
        press("Parameters")
        check(look(window, function(w) return w.specs and w.items end, 0).specs[#o.params + 1].key == "kos_pictures", p[1] .. ": the choice")
        if p[1] == "bodies" then Screen:shot(OUT .. "/" .. TAG .. "-choice.png") end
        window:close()
    end
end
list[#list + 1] = function() -- too slow: 24, and back; not seen: nothing
    open("pendulums")
    local scene, slow = o.scene, 0.025
    o.scene = function(s) local t = time.now() while time.to_s(time.now() - t) < slow do end return scene(s) end
    press("Play")
    run(2)
    local pictures = counted(2) / 2
    check(pictures > 21 and pictures < 26, "a slow device: 24, " .. pictures)
    slow = 0
    run(2.5)
    pictures = counted(1)
    check(pictures > 45, "fast again: the screen's rate, " .. pictures)
    local lid = require("ui/widget/widget"):new{ covers_fullscreen = true, dimen = Screen:getSize(), paintTo = function() end }
    UIManager:show(lid)
    pictures = counted(0.6)
    check(pictures == 0, "what nobody sees computes nothing, " .. pictures)
    UIManager:close(lid)
    run(0.6)
    check(counted(0.5) > 20, "and goes on")
    -- something small on it: the whole window is painted, or it would be painted over
    local note = require("ui/widget/widget"):new{ dimen = require("ui/geometry"):new{ x = 100, y = 300, w = 80, h = 80 },
        paintTo = function(_self, bb) bb:paintRect(100, 300, 80, 80, require("ffi/blitbuffer").COLOR_BLACK) end }
    UIManager:show(note)
    run(0.4)
    check(Screen.bb:getPixel(140, 340):getColorRGB32().r < 40, "it stays on top")
    UIManager:close(note)
    window:close()
end
list[#list + 1] = function() -- stored frames, 24 a second, and what lies between two of them
    local steps, parts, last = 0, 0, 0
    local function animation(between)
        steps, parts, last = 0, 0, 0
        return SimWindow.open{ title = "stored", fps = 24, between = between,
            make = function() return { k = 0 } end, advance = function(s, dt) s.k = s.k + 1 steps, last = steps + 1, 0 check(math.abs(dt - 1 / 24) < 1e-9, "dt") end,
            scene = function(s) local S = require("apps/kos/latexart").scene{ xmin = 0, xmax = 1, ymin = 0, ymax = 1 } S:text(0.5, 0.5, tostring(s.k)) return S end,
            formulas = function() return {} end }
    end
    window = animation()
    press("Play")
    local pictures = counted(1)
    check(steps >= 22 and steps <= 27 and pictures >= 22 and pictures <= 27, "stored frames: 24 a second, " .. steps .. ", " .. pictures)
    window:close()
    window = animation(function(_s, part) parts = parts + 1 check(part >= last and part < 1, "forward") last = part end)
    press("Play")
    pictures = counted(1)
    check(steps >= 22 and steps <= 27 and pictures > 45, "with what lies between: the screen's rate, " .. steps .. ", " .. pictures .. ", " .. parts)
    press("Pause")
    parts = 0
    press("Step")
    run(0.1)
    check(parts == 0, "not on Step")
    window:close()
end
list[#list + 1] = function() -- Android's screen: only the part that is asked for, and the whole page otherwise
    local Sky, BB = require("apps/kos/ui/sky"), require("ffi/blitbuffer")
    check(Sky.active(), "the look of UniOS")
    local page, last = BB.new(Screen.bb.w, Screen.bb.h, BB.TYPE_BBRGB32), nil
    page:fill(BB.COLOR_WHITE)
    local fb = { bb = page, shot = function() end, _updateWindow = function(self) last = self.full_bb:copy() end,
        refreshUIImp = function(self) self:_updateWindow() end, refreshUI = function(self, ...) return self:refreshUIImp(...) end }
    Sky.wrap(fb)
    fb:refreshUI(0, 0, page.w, page.h)
    local empty = last
    page:paintRect(100, 100, 50, 50, BB.COLOR_BLACK)
    page:paintRect(300, 300, 50, 50, BB.COLOR_BLACK)
    Sky.only(fb, 90, 90, 80, 80)
    local function other(x, y) local a, b = empty:getPixel(x, y):getColorRGB32(), last:getPixel(x, y):getColorRGB32() return a.r ~= b.r or a.g ~= b.g or a.b ~= b.b end
    check(other(120, 120) and not other(320, 320), "only that part")
    fb:refreshUI(90, 90, 80, 80)
    check(other(120, 120) and other(320, 320), "the whole page as always")
    UIManager:setDirty("all", "ui") UIManager:forceRePaint()
end
list[#list + 1] = function() -- e-ink keeps its own rate
    local Device = require("device")
    local was = rawget(Device, "hasEinkScreen")
    rawset(Device, "hasEinkScreen", function() return true end)
    for id, rate in pairs{ pendulums = 4, bodies = 12 } do
        open(id)
        press("Reset")
        if look(window, function(w) return w.text == "Play" and w.callback end, 0) then press("Play") end -- or it goes on as it was left
        run(0.2)
        local pictures = counted(2) / 2
        check(math.abs(pictures - rate) <= 1, id .. " on e-ink: " .. pictures)
        window:close()
    end
    rawset(Device, "hasEinkScreen", was)
end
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
