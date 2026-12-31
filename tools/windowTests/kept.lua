-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every simulation program: changed, played, closed and opened again, it is as it was left (apps/kos/keptstate.lua).
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Kept = require("apps/kos/keptstate")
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
local function open(id)
    for _, a in ipairs(require("apps/kos/appregistry"):getApps()) do
        if a.id == id then require("apps/kos/appregistry"):launch(a, { force = true }) end
    end
    window = require("apps/kos/windows").list[1]
end
local function find(text) return look(window, function(w) return w.text == text and w.callback end, 0) end
local function press(text)
    local b = find(text)
    check(b, "button " .. text)
    if b then b.callback() end
end
local function panel() return look(window, function(w) return w.items and w.specs end, 0) end
local steps, values = {}, {}
local function step(f) steps[#steps + 1] = f end
for _, id in ipairs{ "animator", "pendulums", "lightlab", "bodies", "dice", "dioderectifier", "music" } do
    step(function() open(id) end)
    step(function() press("Parameters") end)
    step(function()
        local p = panel()
        check(p, id .. ": the controls are there")
        for _i, spec in ipairs(p.specs) do -- one option further, one step more
            if spec.key ~= "piece" then
                local v = spec.options and spec.options[2] or spec.presets and spec.presets[2][2] or p.state[spec.key] * 1.05
                if type(v) == "table" then v = v.value or v[2] end
                if spec.step and not spec.options then v = math.floor(v / spec.step + 1) * spec.step end
                if Kept.fits(spec, v) and spec.key ~= "n" then p.state[spec.key] = v p.changed(spec.key) end
            end
        end
        values[id] = {}
        for _i, spec in ipairs(p.specs) do values[id][spec.key] = p.state[spec.key] end
        if id ~= "music" then press("Play") end
    end)
    step(function() end)
    step(function()
        shot(id .. "-left")
        window:close()
        local kept = Kept.load(id)
        check(kept and kept.panel and kept.playing == (id ~= "music") and kept.data, id .. ": kept when it closed")
    end)
    step(function() open(id) end)
    step(function()
        shot(id .. "-again")
        local p = panel()
        check(p, id .. ": opens with its controls")
        for k, v in pairs(values[id]) do check(p and p.state[k] == v, id .. ": " .. k .. " is as it was") end
        check(find(id == "music" and "Play" or "Pause"), id .. ": plays on when it was playing, sound waits")
        window:close()
    end)
end
local i = 0
local function go()
    i = i + 1
    if not steps[i] then
        log(n .. " checks, " .. failed .. " failed")
        io.stderr:write(n .. " checks, " .. failed .. " failed\n")
        return UIManager:quit(failed == 0 and 0 or 1)
    end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then check(false, "step " .. i .. " " .. tostring(err)) end
    UIManager:scheduleIn(0.6, go)
end
go()
