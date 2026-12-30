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
local steps = {
    open,
    function()
        local clock = os.clock()
        for _ = 1, 20 do press("Step") UIManager:forceRePaint() end
        log(("one frame: %.1f ms"):format((os.clock() - clock) * 50))
        shot("catching")
        press("Play")
    end,
    function() end,
    function() shot("burning") press("Pause") press("Text…") end,
    function()
        local d = UIManager:getTopmostVisibleWidget()
        if not d.setInputText then for _, e in ipairs(UIManager._window_stack) do if e.widget.setInputText then d = e.widget end end end
        d:setInputText("زمان به صفر می‌رسد\n\\lim_{t \\to \\infty} \\Delta t = 0")
        press("OK", d)
    end,
    function()
        for _ = 1, 70 do press("Step") end
        shot("two-lines")
    end,
    function()
        before = record()
        local fire, text = require("apps/kos/animator").read(before)
        check(fire and #fire == 127 and text:match("^زمان.*\n\\lim"), "the text and the fire are in the record")
        press("Parameters")
    end,
    function() shot("parameters") window:close() end,
    function() check(record() == before, "closing adds nothing") open() end,
    function() press("Formulas") shot("again") window:close() require("apps/kos/filehandlers"):openWith(require("apps/kos/filehandlers"):forFile(file)[1], file) end,
    function() window = require("apps/kos/windows").list[1] check(window.title == "Animator", "the record opens the program") shot("file") press("Entropy frames, one by one") end,
    function() end,
    function()
        local w = UIManager:getTopmostVisibleWidget()
        check(w.nb_pages == 127, "one page for each frame: " .. tostring(w.nb_pages))
        shot("frames")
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
