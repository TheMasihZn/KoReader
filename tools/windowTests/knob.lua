-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The number is the knob (masih, 2027-01-01): in every program with values and in windows of every width it stands in its scale, once, whole, with nothing
-- over it, also when a 0 becomes 888; and a longer number moves nothing.
dofile(DIR .. "/pre.lua")
local wrong = dofile(DIR .. "/knobs.lib.lua")
local Quantum = require("apps/kos/ui/quantum")
local Values = require("apps/kos/ui/values")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local Windows = require("apps/kos/windows")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function find(w, test, depth)
    if type(w) ~= "table" or depth > 20 then return end
    if test(w) then return w end
    for i = 1, #w do local hit = find(w[i], test, depth + 1) if hit then return hit end end
end
local function button(window, text) return find(window, function(w) return w.text == text and w.callback end, 0) end
local function looked(window, name)
    UIManager:forceRePaint()
    local bad, count = wrong(window, name)
    for _, what in ipairs(bad) do check(false, what) end
    n = n + count
    return count
end
local list = {}
for _i, id in ipairs{ "pendulums", "dice", "energy", "music", "bodies", "lightlab", "dioderectifier", "animator" } do
    list[#list + 1] = function()
        local before = {}
        for _, w in ipairs(Windows.list) do before[w] = true end
        require("apps/kos/appregistry"):launch(require("apps/kos/appregistry").app(id), { new = true })
        local window
        for _, w in ipairs(Windows.list) do if not before[w] then window = w end end
        check(window, id .. " opens")
        if not window then return end
        UIManager:forceRePaint()
        looked(window, id)
        local b = button(window, "Parameters")
        check(b, id .. " has parameters")
        if b then b.callback() end
        local q, count = Quantum.rows(1), 0
        for _j, cells in ipairs{ math.floor(Screen:getWidth() / q), 9, 6, 4 } do
            window = Windows.place(window, "float", { want = { x = 0, y = 60, w = math.min(Screen:getWidth(), cells * q), h = math.floor(Screen:getHeight() * 0.8) } }) or window
            UIManager:forceRePaint()
            count = count + looked(window, id .. " " .. cells)
            Screen:shot(OUT .. "/" .. TAG .. "-" .. id .. "-" .. cells .. ".png")
            local panel = find(window, function(w) return w.items and w.specs and w.measure end, 0)
            local places = {}
            for k, c in ipairs(panel and panel.items or {}) do places[k] = { c.left + c.x, c.w } end
            for _k, long in ipairs{ "most", "least", 888 } do
                local was = {}
                for _l, c in ipairs(panel and panel.items or {}) do
                    if c.knob then
                        local s, key = c.spec, c.spec.key
                        was[key] = panel.state[key]
                        panel.state[key] = long == 888 and Values.read(s, "888") or long == "most" and (c.kind == "arrow" and s.to * 8.88 or c.kind == "dial" and 179 or s.max)
                            or (c.kind == "arrow" and math.max(s.min or 0, s.from) or c.kind == "dial" and -180 or s.min)
                    end
                end
                count = count + looked(window, id .. " " .. cells .. " " .. long)
                for k, c in ipairs(panel and panel.items or {}) do check(places[k][1] == c.left + c.x and places[k][2] == c.w, id .. ": " .. c.spec.name .. " stays in its place") end
                for key, v in pairs(was) do panel.state[key] = v end
            end
        end
        log(id, count)
        window:close()
    end
end
list[#list + 1] = function() -- the moment: from 0 to any length
    local TimeBar = require("apps/kos/ui/timebar")
    local now, whole = 0, 0
    local q = Quantum.rows(1)
    local bar = TimeBar:new{ width = 8 * q, height = 8 * q, endless = true, now = function() return now end, length = function() return whole end }
    for _, t in ipairs{ 0, 7, 888, 8888, 88888, 888888, 1e7, 8.88e12, 1e30 } do
        now, whole = t, t * 3
        bar:paintTo(Screen.bb, 0, 0)
        check(bar.knob.w <= q, "a moment stays inside its strip: " .. bar.knob.text)
        check(t >= 1e5 or bar.knob.text == ("%d"):format(t), "all its digits: " .. bar.knob.text)
    end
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
