-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every program is opened, closed in each way there is, and then gets new data, as when a sentence is heard after its page
-- was closed. Nothing of it may stay: not in UIManager's stack, not in the workspace, not as pixels on the screen.
G_reader_settings:saveSetting("kos_win_controls", "bottom")
local U = require("ui/uimanager")
local Event = require("ui/event")
local Screen = require("device").screen
local Reg, W = require("apps/kos/appregistry"), require("apps/kos/windows")
local FM = require("apps/filemanager/filemanager")
local AppWindow = require("apps/kos/appwindow")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end return ok end

local made = {} -- what the programs hold in their hands
local open = AppWindow.open
AppWindow.open = function(self, params) local w = open(self, params) made[#made + 1] = w return w end

local function names()
    local t = {}
    for _, s in ipairs(U._window_stack) do
        local w = s.widget
        t[#t + 1] = tostring(w.name or w.id or w.title or (w.allPanes and "workspace") or "?") .. (w.covers_fullscreen and "*" or "")
    end
    return table.concat(t, " ")
end
local function copy()
    local bb = Screen.full_bb or Screen.bb
    return bb:copy()
end
-- places that a complete repaint changes: they were left over, except in the clock's corner when a new minute began since the last one
local minute
local function ghosts()
    local new_minute = os.date("%M") ~= minute
    minute = os.date("%M")
    U:forceRePaint()
    local was = copy()
    local bb = Screen.full_bb or Screen.bb
    bb:fill(require("ffi/blitbuffer").COLOR_RED or require("ffi/blitbuffer").COLOR_GRAY_7)
    U:setDirty("all", "full")
    U:forceRePaint()
    local now, c = copy(), 0
    for y = 0, now:getHeight() - 1, 9 do for x = 0, now:getWidth() - 1, 9 do
        local a, b = was:getPixel(x, y):getColorRGB32(), now:getPixel(x, y):getColorRGB32()
        if math.abs(a.r - b.r) + math.abs(a.g - b.g) + math.abs(a.b - b.b) > 30
            and not (new_minute and (x > now:getWidth() * 0.75 or x < now:getWidth() * 0.25) and y > now:getHeight() - 90) then c = c + 1 end
    end end
    was:free() now:free()
    return c
end
local ways = {
    button = function(w) w = w.moved_to or w if w.title_bar and w.title_bar.on_close then w.title_bar.on_close() else w:close() end end,
    back = function(w)
        for _ = 1, 4 do -- the first ones may be for a message or a keyboard over the window
            if #W.list == 0 then break end
            U:sendEvent(Event:new("KeyPress", require("device/key"):new("Back", {})))
        end
    end,
    home = function() require("apps/kos/startpage").go() end,
    card = function(w) -- the cross on its card on Home
        require("apps/kos/startpage").go()
        U:forceRePaint()
        local top -- ALM's answer may lie over it
        for _, s in ipairs(U._window_stack) do if s.widget.name == "kos_desktop" then top = s.widget end end
        for _, h in ipairs(top and top.hits or {}) do
            if h.closes and (h.closes == w or h.closes == w.moved_to) then
                h.tap()
                for _, o in ipairs(W.list) do check(o ~= h.closes, "card: still in the window list") end
                return
            end
        end
        check(false, "card: none on Home for " .. tostring(w.name or w.title) .. " | " .. names())
    end,
    itself = function(w) w:close() end,
    manager = function(w) U:close(w) end, -- as for a widget of the whole screen: Service Center did it
}
local steps = {}
local function add(wait, f) steps[#steps + 1] = { wait, f } end
-- LEAVE_ONLY="livestate themes": only these. LEAVE_PART=2/8: every eighth program from the second on, so that parts run side by side.
local only = os.getenv("LEAVE_ONLY")
local mine, of = (os.getenv("LEAVE_PART") or "1/1"):match("(%d+)/(%d+)")
for at, a in ipairs(Reg:getApps()) do
    if at % of == mine % of and (not only or only:find(a.id, 1, true)) then
        for _, way in ipairs{ "button", "back", "home", "card", "itself", "manager" } do
            local base, w
            add(0.1, function()
                for i = #W.list, 1, -1 do pcall(W.list[i].close, W.list[i], true) end
                for i = #require("apps/kos/closedwindows").list, 1, -1 do require("apps/kos/closedwindows").drop(require("apps/kos/closedwindows").list[i]) end
                for i = #U._window_stack, 1, -1 do -- questions and messages of the one before
                    local s = U._window_stack[i]
                    if s and not s.widget.toast and s.widget ~= FM.instance and s.widget.name ~= "kos_desktop" then U:close(s.widget) end
                end
                U:broadcastEvent(Event:new("ShowAppLauncher"))
            end)
            add(0.3, function()
                base = {} for _, s in ipairs(U._window_stack) do base[s.widget] = true end
                made = {}
                local ok, err = pcall(Reg.launch, Reg, a, { force = true, check = true })
                if not ok then log("START", a.id, tostring(err)) end
            end)
            add(0.45, function()
                w = made[1]
                local new = 0
                for _, s in ipairs(U._window_stack) do if not base[s.widget] and not s.widget.toast then new = new + 1 end end
                if new == 0 then w = nil return end
                if not w then log("OTHER", a.id, names()) return end
                local ok, err = xpcall(ways[way], debug.traceback, w)
                check(ok, a.id .. " " .. way .. ": " .. tostring(err))
                local p = w.moved_to or w
                if p.confirm_close and way ~= "button" then p:close(true) end -- it asks first; the answer is yes
            end)
            add(0.55, function()
                if not w then return end
                local at = a.id .. " " .. way .. ": "
                local function there(when)
                    for _, m in ipairs(made) do
                        local p = m.moved_to or m
                        for _, s in ipairs(U._window_stack) do
                            check(s.widget ~= m and s.widget ~= p, at .. "still on the screen " .. when)
                            if s.widget.allPanes then check(not s.widget:isVisible(p), at .. "still in the workspace " .. when) end
                        end
                    end
                    local g = ghosts()
                    if not check(g == 0, at .. g .. " left-over places " .. when .. " | " .. names()) then
                        Screen:shot(OUT .. "/" .. TAG .. "-" .. a.id .. "-" .. way .. ".png")
                    end
                end
                there("after closing")
                for _, m in ipairs(made) do
                    for what, f in pairs{ refresh = function() m:refresh() end, dirty = function() U:setDirty(m, "fast") end, title = function() if way ~= "home" and m.setTitle then m:setTitle("new") end end } do
                        local ok, err = pcall(f)
                        check(ok, at .. what .. ": " .. tostring(err))
                    end
                end
                local ok, err = pcall(function() U:_repaint() end)
                check(ok, at .. "paint: " .. tostring(err))
                there("after new data")
            end)
        end
    end
end
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") U:quit(0) return end
    U:scheduleIn(steps[i][1], function()
        local ok, err = xpcall(steps[i][2], debug.traceback)
        if not ok then check(false, "step " .. i .. ": " .. tostring(err)) end
        step()
    end)
end
FM:showFiles(DIR .. "/..")
step()
