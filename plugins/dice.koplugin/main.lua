-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Dice: the last N rolls against pure chance, and the next roll foretold (apps/kos/dice.lua). The screen is that of all simulations.
Own rolls are kept in <data folder>/dice.rolls, one digit each, only ever added to; "-" takes the one before it back.
]]
local Dice = require("apps/kos/dice")
local LatexArt = require("apps/kos/latexart")
local SimWindow = require("apps/kos/simwindow")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "dice", is_doc_only = false }

local NAMES = { fair = _("Fair"), loaded = _("Loaded: likes the 6"), sticky = _("Sticky: likes to repeat"), own = _("My own rolls") }
local cfg = { die = NAMES.fair, bias = 0.1, last = 100, per_second = 25 }
local seed = os.time() % 1000000

local function kind() for id, name in pairs(NAMES) do if name == cfg.die then return id end end end
local function file() return require("datastorage"):getDataDir() .. "/dice.rolls" end

local function ownRolls()
    local rolls, f = {}, io.open(file(), "rb")
    for c in (f and f:read("*a") or ""):gmatch("[1-6%-]") do
        if c == "-" then table.remove(rolls) else rolls[#rolls + 1] = tonumber(c) end
    end
    if f then f:close() end
    return rolls
end

local function make()
    seed = seed + 1
    return Dice.new{ die = kind(), bias = cfg.bias, seed = seed, rolls = kind() == "own" and ownRolls() or nil }
end

local function scene(d)
    local S = LatexArt.scene{ xmin = 0, xmax = 7, ymin = -0.2, ymax = 1.32 }
    local w, chances = d:window(cfg.last), d:forecast()
    local top = 1 / 3 -- twice the fair share is the full height, or more when a face has more
    for i = 1, 6 do top = math.max(top, w.share[i], chances[i]) end
    local fair, spread = 1 / 6 / top, w.n > 0 and math.sqrt(5 / 36 / w.n) / top or 0
    for i = 1, 6 do
        S:rect(i - 0.32, 0, 0.64, w.share[i] / top, { fill = true, gray = 0.72 })
        S:rect(i - 0.32, chances[i] / top - 0.006, 0.64, 0.012, { fill = true }) -- what is foretold for the next roll
        S:text(i, -0.1, "$" .. i .. "$")
    end
    S:line(0.4, fair, 6.6, fair, { gray = 0.35 })
    for _, k in ipairs{ -2, 2 } do
        local y = fair + k * spread
        if y > 0 and y < 1.05 then S:line(0.4, y, 6.6, y, { gray = 0.7 }) end
    end
    local tail = {}
    for i = math.max(1, d.n - 13), d.n do tail[#tail + 1] = d.rolls[i] end
    if #tail > 0 then S:text(3.5, 1.2, (d.n > 14 and "… " or "") .. table.concat(tail, " ")) end
    return S
end

local function formulas(d)
    local p, best, not_fair = d:forecast()
    local w, s = d:window(cfg.last), d.score
    local lines = { _("next: ") .. ("%d with %.1f%%"):format(best, 100 * p[best]) .. "  ·  " .. (_("not a fair die: ") .. ("%.3g%%"):format(100 * not_fair)) }
    if s.n > 0 then
        lines[#lines + 1] = _("forecast right ") .. ("%d of %d = %.1f%%"):format(s.hits, s.n, 100 * s.hits / s.n) .. _(", always 1/6: 16.7%")
        lines[#lines + 1] = _("one coin on each: ") .. ("%+d"):format(s.money) .. _(", by luck ")
            .. ("\\pm %d"):format(math.floor(math.sqrt(5 * s.n) + 0.5))
    end
    if not_fair < 0.5 then lines[#lines + 1] = _("Nothing beats 1/6 so far: no memory seen.") end
    lines[#lines + 1] = ("last %d of %d: 16.7%%, lines at \\pm %.1f%%"):format(w.n, d.n, w.n > 0 and 200 * math.sqrt(5 / 36 / w.n) or 0)
    local parts = {}
    for _i, N in ipairs(Dice.WINDOWS) do
        if N <= d.n then parts[#parts + 1] = ("%d: %.0f%%"):format(N, 100 * d:window(N).p) end
    end
    if #parts > 0 then
        lines[#lines + 1] = _("as far off by chance, in the last")
        lines[#lines + 1] = table.concat(parts, "  ")
    end
    return lines
end

local params = {
    { key = "die", name = _("Die"), options = { NAMES.fair, NAMES.loaded, NAMES.sticky, NAMES.own } },
    { key = "last", name = _("Look at the last"), options = Dice.WINDOWS },
    { key = "bias", name = _("How unfair"), min = 0, max = 1, step = 0.01 },
    { key = "per_second", name = _("Rolls per second"), open = true, from = 1, to = 5000, min = 1, max = 25000 },
}

local function advance(d, dt)
    if d.die == "own" then return false end
    local due = (d.due or 0) + cfg.per_second * dt -- a part of a roll waits for the next picture
    d.due = due % 1
    if due >= 1 then d:roll(math.floor(due)) end
end

local function write(text)
    local f = io.open(file(), "ab")
    if f then f:write(text) f:close() end
end

local function buttons()
    local out = {}
    for face = 1, 6 do
        out[face] = { text = tostring(face), means = false, callback = function(d, set, stop)
            stop()
            write(tostring(face))
            if d.die == "own" then d:add(face) return set(d) end
            cfg.die = NAMES.own
            set(make())
        end }
    end
    out[7] = { text = "⌫", means = false, callback = function(_d, set, stop)
        if #ownRolls() == 0 then return end
        stop()
        write("-")
        cfg.die = NAMES.own
        set(make())
    end }
    return out
end

function App:launchApp()
    SimWindow.open{
        id = "dice",
        title = _("Dice"),
        make = make, advance = advance, scene = scene, formulas = formulas,
        step = function(d, frame) -- to the next roll
            local n = d.n
            while d.die ~= "own" and d.n == n do frame() end
        end,
        params = params, values = cfg,
        changed = function(_d, key) if key == "die" or key == "bias" then return make() end end,
        export = function(d) return LatexArt.tikz(scene(d)) end,
        actions = buttons(),
        keep = function(d) if d.die ~= "own" then return require("apps/kos/keptstate").pack(d) end end, -- own rolls have their file
        paper = 5,
    }
end

return App
