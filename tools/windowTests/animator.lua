-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Animator: a text burns, another text, kept, opened from its file (apps/kos/animator.lua, plugins/animator.koplugin).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function look(w, want, depth)
    if type(w) ~= "table" or depth > 14 then return end
    if want(w) then return w end
    for i = 1, #w do local hit = look(w[i], want, depth + 1) if hit then return hit end end
end
local window
local function open()
    local Reg = require("apps/kos/appregistry")
    Reg:launch(Reg.app("animator"), { force = true })
    window = require("apps/kos/windows").list[1]
end
local function press(text, where)
    local b = look(where or window, function(w) return w.text == text and w.callback end, 0)
    check(b, "button " .. text)
    if b then b.callback() end
end
local file = require("apps/kos/home").get() .. "/animator/animator.record"
local function record() return require("util").readFromFile(file, "rb") or "" end
local before
local Letters, Geom = require("apps/kos/letters"), require("ui/geometry")
--- The picture and its simulation: they hide in the closures of the window, so the record says what is there.
local function finger(ges, x, y, more)
    local e = { ges = ges, pos = Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 }, time = 0 }
    for k, v in pairs(more or {}) do e[k] = v end
    UIManager:sendEvent(require("ui/event"):new("Gesture", e))
end
local function pic() return look(window, function(w) return w.scene and w.dimen end, 0) end
local function drag(points, last) -- on the picture, in pixels
    local d = pic().dimen
    local x0, y0 = d.x + points[1], d.y + points[2]
    finger("touch", x0, y0)
    for i = 3, #points, 2 do finger("pan", d.x + points[i], d.y + points[i + 1], { start_pos = Geom:new{ x = x0, y = y0, w = 0, h = 0 } }) end
    local x1, y1 = d.x + points[#points - 1], d.y + points[#points]
    if last == "swipe" then finger("swipe", x0, y0, { end_pos = Geom:new{ x = x1, y = y1, w = 0, h = 0 }, direction = "east", distance = 100 })
    else finger("pan_release", x1, y1) end
    UIManager:forceRePaint()
end
local function tap(x, y)
    local d = pic().dimen
    finger("touch", d.x + x, d.y + y)
    finger("tap", d.x + x, d.y + y)
    UIManager:forceRePaint()
end
--- The view is the same as in the program: all letters as large as 86 % of the picture.
local function view(doc)
    local d = pic().dimen
    local x0, y0, x1, y1 = Letters.box(doc)
    local scale = math.min(d.w * 0.86 / (x1 - x0), d.h * 0.86 / (y1 - y0))
    return function(x, y) return d.w / 2 + (x - (x0 + x1) / 2) * scale, d.h / 2 + (y - (y0 + y1) / 2) * scale end
end
local Kept = require("apps/kos/keptstate")
local function kept() window.onFlushSettings() return Kept.load("animator") end
local function now() return assert(Letters.read(kept().data.text)) end
local function picked()
    local out, doc = {}, now()
    for i in kept().data.picked:gmatch("%d+") do out[#out + 1] = doc[tonumber(i)].name end
    return table.concat(out)
end
local function middle(doc, set) local x0, y0, x1, y1 = Letters.box(doc, set) return (x0 + x1) / 2, (y0 + y1) / 2, x0, y0, x1, y1 end
local steps = {
    open,
    function()
        local clock = os.clock()
        for _ = 1, 20 do press("Step") UIManager:forceRePaint() end
        log(("one frame: %.1f ms"):format((os.clock() - clock) * 50))
        shot("start")
        local doc = now()
        check(#doc == 23, "the formula of the start: " .. #doc)
        local to = view(doc)
        local x, y = to(middle(doc, { [1] = true }))
        tap(x, y) check(picked() == "limt=t", "row " .. picked()) shot("row")
        tap(x, y) check(picked():find("l", 1, true) and picked() ~= "limt=t", "column " .. picked())
        tap(x, y) check(picked() == "limt=tt=∞∞=t=0∞=0", "size " .. picked())
        tap(x, y) check(picked() == "l", "letter " .. picked())
        tap(x, y) check(picked() == "limt=t", "round again " .. picked())
        tap(3, 3) check(picked() == "", "nothing " .. picked())
        x, y = to(middle(doc, { [7] = true }))
        tap(x, y) check(picked() == "t→∞", "the index " .. picked())
    end,
    function() -- the lasso, slowly and as a quick swipe
        local doc = now()
        local to = view(doc)
        local function round(set, last)
            local _, _, a, b, c, d = middle(doc, set)
            a, b = to(a - 6, b - 6)
            c, d = to(c + 6, d + 6)
            tap(3, 3)
            drag({ a, b, c, b, c, d, a, d }, last)
        end
        round({ [1] = true, [2] = true, [3] = true }) check(picked() == "lim", "lasso " .. picked()) shot("lasso")
        round({ [4] = true, [5] = true }, "swipe") check(picked() == "t=", "quick lasso " .. picked())
        local function memory() for l in io.lines("/proc/self/status") do local k = l:match("^VmRSS:%s+(%d+)") if k then return tonumber(k) / 1024 end end end
        local before
        for i = 1, 20 do round({ [1] = true, [2] = true, [3] = true }) if i == 5 then before = memory() end end
        check(memory() - before < 40, ("fifteen lassos keep no memory: %.0f MB"):format(memory() - before))
        tap(3, 3)
        drag({ 2, 2, 40, 2, 40, 30, 2, 30 }) check(picked() == "", "empty ground is nothing")
        -- pull the lower right corner of the index
        local x, y = to(middle(doc, { [7] = true }))
        tap(x, y)
        local set = { [7] = true, [8] = true, [9] = true }
        local _, _, x0, y0, x1, y1 = middle(doc, set)
        local ax, ay = to(x1, y1)
        local bx, by = to(x1 + (x1 - x0) * 0.5, y1 + (y1 - y0) * 0.5)
        drag{ ax, ay, (ax + bx) / 2, (ay + by) / 2, bx, by }
        local new = now()
        local _, _, u0, v0, u1, v1 = middle(new, set)
        check(math.abs((u1 - u0) / (x1 - x0) - 1.5) < 0.06 and math.abs((v1 - v0) / (y1 - y0) - 1.5) < 0.06 and math.abs(u0 - x0) < 2 and math.abs(v0 - y0) < 2,
            ("stretched: %.2f %.2f"):format((u1 - u0) / (x1 - x0), (v1 - v0) / (y1 - y0)))
        check(math.abs(new[7].size / doc[7].size - 1.5) < 0.05 and new[1].size == doc[1].size, "the group has a new size, the others not")
        shot("stretched")
        press("Use at start")
    end,
    function()
        local folder = require("datastorage"):getDataDir() .. "/settings/"
        local text = require("util").readFromFile(folder .. "motto.txt", "rb")
        local doc = text and Letters.read(text)
        check(doc and #doc == 23 and doc.outline == 3 and doc[7].size == now()[7].size, "the start has the letters")
        check(require("apps/kos/animator").read(require("util").readFromFile(folder .. "fire.record", "rb")), "and the fire")
        shot("message")
        local d = UIManager:getTopmostVisibleWidget()
        if d ~= window then UIManager:close(d) end
        before = kept().data.text
        press("Play")
    end,
    function() end,
    function() shot("burning") press("Pause") check(kept().data.text == before, "playing changes no letter") press("Text…") end,
    function()
        local d = UIManager:getTopmostVisibleWidget()
        if not d.setInputText then for _, e in ipairs(UIManager._window_stack) do if e.widget.setInputText then d = e.widget end end end
        d:setInputText("زمان به صفر می‌رسد\n\\lim_{t \\to \\infty} \\Delta t = 0")
        press("OK", d)
    end,
    function()
        local clock = os.clock()
        UIManager:forceRePaint()
        log(("typed text: %.1f ms"):format((os.clock() - clock) * 1000))
        for _ = 1, 30 do press("Step") end
        shot("typed")
    end,
    function()
        kept()
        before = record()
        local fire, text, kind = require("apps/kos/animator").read(before)
        check(fire and #fire == 64 and kind == "text" and text:match("^زمان.*\n\\lim"), "the text and the fire are in the record")
        press("Parameters")
    end,
    function() shot("parameters") window:close() end,
    function() check(record() == before, "closing adds nothing") open() end,
    function() press("Formulas") shot("again") window:close() require("apps/kos/filehandlers"):openWith(require("apps/kos/filehandlers"):forFile(file)[1], file) end,
    function() window = require("apps/kos/windows").list[1] check(window.title == "Animator", "the record opens the program") shot("file") press("Entropy frames, one by one") end,
    function() end,
    function()
        local w = UIManager:getTopmostVisibleWidget()
        check(w.nb_pages == 64, "one page for each frame: " .. tostring(w.nb_pages))
        shot("frames")
    end,
    function() -- animations of one's own (apps/kos/formulafield.lua)
        local folder = require("apps/kos/qfractal").here() .. "/formulas"
        require("util").makePath(folder)
        for name, text in pairs{ waves = "# Waves\nspeed = 2\nlight = 0.5 + 0.5·sin(2·π·(3·x + speed·t))\n", heavy = "light = nothing\n",
            numbers = "# Numbers\na = 2\nb = a·3\n" } do
            require("util").writeToFile(text, folder .. "/" .. name .. ".formulas")
        end
        for _ = 1, 9 do
            local d = UIManager:getTopmostVisibleWidget()
            if d and d.nb_pages then UIManager:close(d) end
        end
        window:close()
        open()
        check(record():match(".*\n%l+ (%w+)") == "fire", "the fire is the one that is seen by itself")
        press("Parameters")
    end,
    function()
        local panel = look(window, function(w) return w.specs and w.items end, 0)
        local c = panel.items[3]
        check(table.concat(c.spec.options, " ") == "Fire waves", "to choose from: " .. table.concat(c.spec.options, " "))
        check(#panel.items == 4 and panel.items[4].spec.key == "heat", "the fire has its heat")
        panel:set(c, "waves")
    end,
    function()
        local panel = look(window, function(w) return w.specs and w.items end, 0)
        check(#panel.items == 4 and panel.items[4].spec.name == "speed", "the waves have their speed")
        shot("waves-parameters")
        panel:set(panel.items[4], 3)
        press("Formulas")
        for _ = 1, 5 do press("Step") end
        shot("waves")
        window:close()
        check(record():match(".*\n%l+ (%w+)"):find("^f%d+$"), "the waves are in the record")
        open()
        check(kept().values.formula == "waves" and kept().values["in waves speed"] == 3 and kept().data.k == 6, "left with the waves, back with the waves")
        window:close()
        require("os").remove(require("apps/kos/qfractal").here() .. "/formulas/waves.formulas")
        local H = require("apps/kos/filehandlers")
        H:openWith(H:forFile(file)[1], file)
    end,
    function()
        window = require("apps/kos/windows").list[1]
        press("Step")
        check(window.title == "Animator", "a record plays without its formula")
        shot("without")
        window:close()
        local H, path = require("apps/kos/filehandlers"), require("apps/kos/qfractal").here() .. "/waves two.formulas"
        require("util").writeToFile("light = x·t\n", path)
        H:openWith(H:forFile(path)[1], path)
    end,
    function()
        window = require("apps/kos/windows").list[1]
        check(window.title == "Animator" and kept, "an animation opens in the Animator")
        shot("file-formula")
        window:close()
        local H, path = require("apps/kos/filehandlers"), require("apps/kos/qfractal").here() .. "/formulas/numbers.formulas"
        H:openWith(H:forFile(path)[1], path)
    end,
    function()
        window = require("apps/kos/windows").list[1]
        check(window.title == "Numbers", "other formulas still open in Formulas: " .. tostring(window.title))
    end,
}
local i = 0
local function go()
    i = i + 1
    if not steps[i] then
        io.stderr:write(n .. " checks, " .. failed .. " failed\n")
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then check(false, "step " .. i .. " " .. tostring(err)) end
    UIManager:scheduleIn(1.5, go)
end
go()
