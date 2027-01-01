-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Opens every part of UniOS and measures it against the rules of functions/motionRules.function: how big the things to
-- touch are, how many choices a menu has, and how long it takes until something is seen. Writes OUT/audit-<size>.tsv.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local Style = require("apps/kos/winstyle")
local Motion = require("apps/kos/ui/motion")
local time = require("ui/time")
local AppRegistry, Windows = require("apps/kos/appregistry"), require("apps/kos/windows")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local SMALL, SLOW = 36, 400 -- dp, with 10 dp around it that count too; milliseconds
local ALLOWED = { terminal = 2, texteditor = 2, jsonview = 2 } -- the keyboard's own small keys and handle
local out = io.open(OUT .. "/" .. TAG .. ".tsv", "w")
local dp = Style.dp(100) / 100
local Aligned = dofile(DIR .. "/aligned.lua")
-- No two things out of line with each other (masih, 2026-12-31). Only labels inside a drawing, letters on keys and the rings round the
-- hand may stand elsewhere: how many each of these has at most.
-- numbers in the middle of their own scales (size: three numbers and two units), and words in drawings
local DRAWN = { terminal = 60, energy = 8, dice = 6, dioderectifier = 3, desktop = 6, handwriting = 6, themes = 3, size = 6, music = 2, gemma = 2, bodies = 3,
    lightlab = 2, zorinremote = 1, icons = 1, search = 1, keyboard = 60 }

local OVER = {} -- how many things may lie over others

--- Every thing in a widget that takes a tap: { name, x, y, w, h }.
local function targets(root)
    local found, seen = {}, {}
    local function look(w, depth)
        if type(w) ~= "table" or seen[w] or depth > 40 then return end
        seen[w] = true
        for _, h in ipairs(type(w.hits) == "table" and w.hits or {}) do
            if h.tap and not h.line then -- the two lines of the fixed line only open something to read
                found[#found + 1] = { name = "area", x = h.x, y = h.y, w = h.w, h = h.h }
            end
        end
        for name, ev in pairs(type(w.ges_events) == "table" and w.ges_events or {}) do
            local g = type(ev) == "table" and ev[1]
            if type(g) == "table" and g.ges == "tap" then
                local ok, r = pcall(function() return type(g.range) == "function" and g.range() or g.range end)
                if ok and type(r) == "table" and r.w and r.w > 0 and r.h > 0 and r.w * r.h < Screen:getWidth() * Screen:getHeight() / 3
                    and w.enabled ~= false and (w.callback or w.tap_input or not (w.icon or w.text)) then
                    found[#found + 1] = { name = tostring(w.text or w.icon or w.title or name), x = r.x or 0, y = r.y or 0, w = r.w, h = r.h }
                end
            end
        end
        for i = 1, #w do look(w[i], depth + 1) end
    end
    look(root, 0)
    return found
end

local function shown(before)
    local list = {}
    for _, w in ipairs(Windows.list) do if not before[w] then list[#list + 1] = w end end
    for _, s in ipairs(UIManager._window_stack) do
        local w = s.widget
        if not before[w] and not w.toast and w.name ~= "Workspace" then list[#list + 1] = w end
    end
    return list
end

local function measure(id, before, ms)
    local small, count = {}, 0
    for _, w in ipairs(shown(before)) do
        for _, t in ipairs(targets(w)) do
            count = count + 1
            local tw, th = (t.w + 1) / dp, (t.h + 1) / dp -- one pixel may be lost to rounding
            local edge = t.x <= 0 or t.x + t.w >= Screen:getWidth() -- the edge of the screen stops the finger
            if math.min(edge and tw * 2 or tw, th) < SMALL then small[#small + 1] = ("%s %dx%d"):format(t.name:gsub("%s+", " "):sub(1, 24), tw, th) end
        end
        local menu = w.buttontable and w.buttons
        if menu then check(#menu <= 8, id .. ": " .. #menu .. " choices at once") end
    end
    out:write(table.concat({ id, math.floor(ms), count, #small, table.concat(small, "; ") }, "\t"), "\n")
    out:flush()
    check(#small <= (ALLOWED[id] or 0), id .. ": " .. #small .. " things are small to touch: " .. table.concat(small, "; "):sub(1, 200))
    check(ms <= SLOW, id .. ": " .. math.floor(ms) .. " ms until something is seen")
    if #small > 0 then log("SMALL", id, #small, table.concat(small, "; "):sub(1, 300)) end
    if ms > SLOW then log("SLOW", id, math.floor(ms)) end
end

local Sky, Blitbuffer = require("apps/kos/ui/sky"), require("ffi/blitbuffer")
--- What masih should never have to point at (2026-12-25): white areas, text at the very edge, words that are cut.
local function looks(id, before)
    local page = Screen.full_bb or Screen.bb
    local seen = Sky.present(page)
    local w, h, white, all = seen:getWidth(), seen:getHeight(), 0, 0
    for y = 3, h - 1, 23 do
        for x = 3, w - 1, 23 do
            local c = seen:getPixel(x, y):getColorRGB32()
            all = all + 1
            if c.r > 235 and c.g > 235 and c.b > 235 then white = white + 1 end
        end
    end
    check(white < all * 0.06, ("%s: %d %% of the screen is white"):format(id, white * 100 / all))
    -- the margin of a program's content
    local top = Windows.list[#Windows.list]
    if top and not before[top] and top.bar_rect and not top.edge and not id:find("terminal") then
        local bar, ink = top.bar_rect, 0
        for y = bar.y + bar.h + math.floor(dp * 8), h - math.floor(dp * 60), 3 do
            for x = 0, math.floor(dp * 4), 2 do
                local c = seen:getPixel(x, y):getColorRGB32()
                if Style.dark() == (c.r > 128) then ink = ink + 1 end
            end
        end
        check(ink == 0, id .. ": something stands at the very edge, " .. ink .. " pixels")
    end
    seen:free()
    -- words that are cut, and things beyond the screen
    local cut, out_of = {}, {}
    local done = {}
    local function look(wi, depth)
        if type(wi) ~= "table" or done[wi] or depth > 40 then return end
        done[wi] = true
        if rawget(wi, "_is_truncated") and wi.text then cut[#cut + 1] = tostring(wi.text):sub(1, 40) end
        local d = wi.dimen
        if (wi.callback or wi.tap_input) and d and d.x and d.w and d.w > 0 and (d.x < -1 or d.x + d.w > w + 1) then
            out_of[#out_of + 1] = tostring(wi.text or wi.icon)
        end
        for i = 1, #wi do look(wi[i], depth + 1) end
    end
    for _, wi in ipairs(shown(before)) do look(wi, 0) end
    for _, wi in ipairs(shown(before)) do -- a value that is written twice, or not whole
        for _, what in ipairs((dofile(DIR .. "/knobs.lib.lua")(wi, id))) do check(false, what) end
    end
    check(#out_of == 0, id .. ": beyond the screen: " .. table.concat(out_of, "; "))
    if #cut > 0 then log("CUT", id, #cut, table.concat(cut, "; "):sub(1, 300)) end
    check(#cut <= 1, id .. ": " .. #cut .. " texts are cut") -- one: a path or a sentence below the title
end

local function set()
    local s = {}
    for _, w in ipairs(UIManager._window_stack) do s[w.widget] = true end
    for _, w in ipairs(Windows.list) do s[w] = true end
    return s
end

local function closeNew(before)
    for _ = 1, 20 do
        local list = shown(before)
        local w = list[1]
        if not w then return end
        if w.kos_app or w.close then pcall(w.close, w, true) Windows.remove(w) end
        pcall(UIManager.close, UIManager, w)
        for i = #UIManager._window_stack, 1, -1 do if UIManager._window_stack[i].widget == w then table.remove(UIManager._window_stack, i) end end
    end
end

local jobs = {}
local function part(id, fn) jobs[#jobs + 1] = { id, fn } end
part("start", function() require("apps/kos/winstart").toggle() end)
part("desktop", function() require("apps/kos/windesktop").open() end)
part("switcher", function() Windows.showSwitcher() end)
part("sort", function() require("apps/kos/winexplorer").sortMenu(require("apps/filemanager/filemanager").instance) end)
part("view", function() require("apps/kos/winexplorer").viewMenu(require("apps/filemanager/filemanager").instance) end)
part("top menu", function() require("apps/filemanager/filemanager").instance.menu:onShowMenu() end)
part("keyboard", function()
    local d = require("ui/widget/inputdialog"):new{ title = "Name", input = "", buttons = { { { text = "Cancel" }, { text = "OK" } } } }
    UIManager:show(d) d:onShowKeyboard()
end)
for _, a in ipairs(AppRegistry:getApps()) do part(a.id, function() AppRegistry:launch(a, { force = true, check = true }) end) end

-- AUDIT_PICTURES=no: only the checks, which is much faster
-- AUDIT_PART=2/3: only the second third of the parts, so that several can run at the same time
local mine, of = (os.getenv("AUDIT_PART") or "1/1"):match("(%d+)/(%d+)")
local at = mine - of
local function step()
    at = at + of
    local job = jobs[at]
    if not job or os.getenv("AUDIT_MOST") and at > tonumber(os.getenv("AUDIT_MOST")) then
        out:close()
        log(("%d checks, %d failed"):format(n, failed))
        return UIManager:quit(0)
    end
    local before = set()
    UIManager:sendEvent(Event:new("Gesture", { ges = "touch", pos = Geom:new{ x = 200, y = 200, w = 0, h = 0 }, time = time.now() }))
    local t0 = time.now()
    local ok, err = xpcall(job[2], debug.traceback)
    check(ok, job[1] .. ": " .. tostring(err))
    local painted, perr = pcall(UIManager._repaint, UIManager)
    check(painted, job[1] .. " paints: " .. tostring(perr))
    local ms = time.to_ms(time.now() - t0)
    UIManager:scheduleIn(0.5, function()
        pcall(measure, job[1], before, ms)
        Aligned.record(shown(before))
        UIManager:setDirty("all", "ui")
        UIManager:forceRePaint()
        local off, all, rows = Aligned.off()
        if #rows > 0 then
            local r = {}
            for i, t in ipairs(rows) do r[i] = ("%s %d,%d %d"):format(t.text:match("[^/]*$"):sub(1, 24), t.x, t.y, t.h) end
            check(#rows <= math.max(1, job[1] == "desktop" and 14 or DRAWN[job[1]] or 0), job[1] .. ": rows out of line: " .. table.concat(r, " | "):sub(1, 200))
            log("OFFROW", job[1], #rows, table.concat(r, " | "))
        end
        local names = {}
        for i, t in ipairs(off) do names[i] = ("%s %s %d,%d %dx%d %s"):format(t.kind, t.text:gsub("%s+", " "):match("[^/]*$"):sub(1, 30), t.x, t.y, t.w, t.h, t.why) end
        check(#off <= (DRAWN[job[1]] or 0), ("%s: %d of %d stand beside the grid: %s"):format(job[1], #off, all, table.concat(names, " | "):sub(1, 200)))
        if #off > 0 then log("OFFGRID", job[1], #off .. "/" .. all, table.concat(names, " | ")) end
        local over, pairs_ = Aligned.over(), {}
        for i, p in ipairs(over) do
            for j, t in ipairs(p) do p[j] = ("%s %s %d,%d %dx%d"):format(t.kind, t.text:gsub("%s+", " "):match("[^/]*$"):sub(1, 24), t.x, t.y, t.w, t.h) end
            pairs_[i] = p[1] .. " over " .. p[2]
        end
        check(#over <= (OVER[job[1]] or 0), ("%s: %d things lie over others: %s"):format(job[1], #over, table.concat(pairs_, " | "):sub(1, 400)))
        if #over > 0 then log("OVER", job[1], #over, table.concat(pairs_, " | "):sub(1, 1500)) end
        local fine, why = pcall(looks, job[1], before)
        check(fine, job[1] .. ": " .. tostring(why))
        if os.getenv("AUDIT_PICTURES") ~= "no" then Screen:shot(OUT .. "/" .. TAG .. "-" .. job[1]:gsub("%W", "") .. ".png") end
        closeNew(before)
        UIManager:setDirty("all", "ui")
        UIManager:nextTick(step)
    end)
end
step()
