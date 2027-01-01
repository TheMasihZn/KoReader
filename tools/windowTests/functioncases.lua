-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The examples of the functions ownUpdates and onlyVisible, carried out by the code itself.
dofile(DIR .. "/pre.lua")
local UIManager, Screen = require("ui/uimanager"), require("device").screen
local Own, Seen = require("apps/kos/ui/own"), require("apps/kos/ui/seen")
local Geom, BB, Widget, JSON, time = require("ui/geometry"), require("ffi/blitbuffer"), require("ui/widget/widget"), require("json"), require("ui/time")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local W, H = Screen:getWidth(), Screen:getHeight()
local function run(seconds)
    local till = time.now() + time.s(seconds)
    while time.now() < till do UIManager:_checkTasks() UIManager:_repaint() require("ffi/util").usleep(2000) end
end
local function thing(r, colour, page)
    local w = Widget:new{ name = "example", covers_fullscreen = page, dimen = Geom:new{ x = r[1], y = r[2], w = r[3], h = r[4] }, paints = 0 }
    function w:paintTo(bb) self.paints = self.paints + 1 bb:paintRect(r[1], r[2], r[3], r[4], colour) end
    return w
end
local function window() return thing({ 0, 0, W, H }, BB.COLOR_WHITE, true) end
local Do = {}
function Do.ownUpdates(case)
    local w, over = window(), {}
    UIManager:show(w)
    for i, r in ipairs(case.over) do over[i] = thing(r, BB.COLOR_BLACK) UIManager:show(over[i]) end
    run(0.05)
    local c = case.change
    local part = Geom:new{ x = c[1], y = c[2], w = c[3], h = c[4] }
    local function paint(colour) Own.paint(w, part, function(bb) bb:paintRect(c[1], c[2], c[3], c[4], colour) end) run(0.05) end
    paint(BB.COLOR_WHITE) -- what lies over it is asked for its shape once
    for _i, o in ipairs(over) do o.paints = 0 end
    paint(BB.COLOR_GRAY)
    local pixels, painted, grey = 0, 0, BB.COLOR_GRAY.a
    for y = 0, H - 1 do for x = 0, W - 1 do if Screen.bb:getPixel(x, y):getColor8().a == grey then pixels = pixels + 1 end end end
    for _i, o in ipairs(over) do painted = painted + o.paints UIManager:close(o) end
    UIManager:close(w)
    return { pixels = pixels, over = painted }
end
function Do.onlyVisible(case)
    local w, over, pictures = window(), {}, 0
    UIManager:show(w)
    local part = Geom:new{ x = 10, y = 10, w = 50, h = 50 }
    local again = Seen.each(0.02, w, function() pictures = pictures + 1 Own.paint(w, part, function(bb) bb:paintRect(10, 10, 50, 50, BB.COLOR_GRAY) end) end)
    again()
    for i, r in ipairs(case.over or {}) do over[i] = thing(type(r) == "table" and r or { 0, 0, W, H }, BB.COLOR_BLACK, r == "page" or nil) UIManager:show(over[i]) end
    if case.put_away then w._minimized = true end
    if case.surface == false then Seen.leave(true) end
    run(0.3)
    pictures = 0
    local out = { seen = Seen.now(w) }
    run(0.3)
    out.pictures = pictures > 0
    for _i, o in ipairs(over) do UIManager:close(o) end
    w._minimized = nil
    Seen.leave(false)
    UIManager:setDirty("all", "ui")
    run(0.2)
    pictures = 0
    run(0.3)
    out.again = pictures > 0
    w.closed = true
    UIManager:close(w)
    return out
end
local function lines(name, what)
    local out = {}
    for l in io.lines(DIR .. "/../../functions/" .. name .. ".function/" .. name .. "." .. what) do out[#out + 1] = JSON.decode(l) end
    return out
end
UIManager:scheduleIn(1, function()
    for _i, name in ipairs{ "ownUpdates", "onlyVisible" } do
        local asked, answers = lines(name, "input"), lines(name, "output")
        check(#asked > 0 and #asked == #answers, name .. ": a line for each line")
        for i, case in ipairs(asked) do
            local ok, got = pcall(Do[name], case)
            check(ok, name .. " " .. i .. ": " .. tostring(got))
            for k, v in pairs(ok and answers[i] or {}) do check(got[k] == v, ("%s %d: %s is %s, not %s"):format(name, i, k, tostring(got[k]), tostring(v))) end
        end
    end
    log(("%d checks, %d failed"):format(n, failed))
    UIManager:quit(failed == 0 and 0 or 1)
end)
UIManager:run()
