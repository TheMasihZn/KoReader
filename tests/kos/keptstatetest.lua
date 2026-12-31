-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- Simulations reopen as they were left (apps/kos/keptstate.lua).   luajit tests/kos/keptstatetest.lua
Every simulation program is opened, changed, run, closed, forgotten and opened again, with the shared files in a folder of its own. ]]
package.path = "frontend/?.lua;" .. package.path
unpack = unpack or table.unpack
math.pow = math.pow or function(a, b) return a ^ b end
math.atan2 = math.atan2 or math.atan
math.log10 = math.log10 or function(x) return math.log(x, 10) end
local Kept = require("apps/kos/keptstate")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end

local function same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if type(v) ~= "function" and not same(v, b[k]) then return false end end
    for k, v in pairs(b) do if a[k] == nil and type(v) ~= "function" then return false end end
    return true
end
local odd = { 1, 2.5, -1e-300, 0.1, "a;b:c{}\n\0", { [3] = true, x = false, ["1"] = "one" }, math.huge, {} }
check(same(Kept.read(Kept.text(odd)), odd), "text and back")
local whole = Kept.text(odd)
for i = 1, #whole - 1 do check(Kept.read(whole:sub(1, i)) == nil, "half a text is nothing, at " .. i) end
for _, bad in ipairs{ "", "x", "{", "{nnan;t}", "n1", "s9:a", "s-3:abc", "tt", "os.exit()" } do check(Kept.read(bad) == nil, "damaged: " .. bad) end
local shared = {}
check(Kept.pack{ a = shared, b = shared } == nil, "a table in two places can't be described")
check(Kept.pack{ f = print, x = 1 }.x == 1 and Kept.pack{ f = print }.f == nil, "functions stay behind")
for _, c in ipairs{
    { { type = "bool" }, true, true }, { { type = "bool" }, 1, false }, { { options = { 1, 2 } }, 2, true }, { { options = { 1, 2 } }, 3, false },
    { { open = true }, -1, false }, { { min = 0, max = 2 }, 2.1, false }, { { min = 0, max = 2 }, 0 / 0, false }, { { type = "angle" }, -30, true },
} do check(Kept.fits(c[1], c[2]) == c[3], "fits: " .. tostring(c[2])) end

-- the examples of the function, the same as for the web pages; JSON becomes a table of Lua
local want = {}
for line in io.lines("functions/keepAsLeft.function/keepAsLeft.output") do want[#want + 1] = line == "true" end
local i = 0
for line in io.lines("functions/keepAsLeft.function/keepAsLeft.input") do
    i = i + 1
    local example = assert((loadstring or load)("return " .. line:gsub('"(%a+)":', "%1="):gsub("%[", "{"):gsub("%]", "}")))()
    check(Kept.fits(example[1], example[2]) == want[i], "example " .. i)
end
check(i == #want and i > 9, "every example has an answer")

-- the programs themselves; only the screen around them is another one
local home = os.tmpname() os.remove(home) assert(os.execute("mkdir -p " .. home))
local function class() local C = {} C.__index = C
    function C:extend(o) o = o or {} o.__index = o return setmetatable(o, self) end
    return C end
local o
package.loaded["ui/widget/container/widgetcontainer"] = class()
package.loaded.gettext = setmetatable({ ngettext = function(a, b, k) return k == 1 and a or b end }, { __call = function(_, s) return s end })
package.loaded.datastorage = { getDataDir = function() return home end }
package.loaded.util = { makePath = function(p) os.execute("mkdir -p '" .. p .. "'") end }
package.loaded["ui/time"] = { now = os.clock }
package.loaded.logger = { warn = print }
for _, m in ipairs{ "ui/widget/infomessage", "apps/kos/sound", "ui/uimanager" } do package.loaded[m] = {} end
package.loaded["apps/kos/ui/controls"] = { GRAVITY = { { "Earth", 9.81 }, { "Moon", 1.62 } } }
package.loaded["apps/kos/simwindow"] = { open = function(p) o = p end }
local function launch(id) local App = dofile("plugins/" .. id .. ".koplugin/main.lua") App.path = "plugins/" .. id .. ".koplugin" if App.init then App:init() end App:launchApp() end
local function picture(sim) return Kept.text(o.formulas(sim)), o.scene(sim) end
local changes = {
    pendulums = { n = 2, g = 1.62, angle = -40 }, lightlab = { slits = 1, per_second = 77 }, bodies = { pace = 2 },
    dice = { die = "Loaded: likes the 6", last = 10 }, dioderectifier = {}, music = { piece = "Shur", tempo = 95, A4 = 432 },
}
for id, new in pairs(changes) do
    launch(id)
    check(o.id == id, id .. " has a name in the store")
    local sim = Kept.start(o, Kept.load(id))
    for _, spec in ipairs(o.params) do
        if new[spec.key] ~= nil then
            check(Kept.fits(spec, new[spec.key]), id .. ": the test sets a possible " .. spec.key)
            o.values[spec.key] = new[spec.key]
            if id ~= "music" then sim = o.changed(sim, spec.key) or sim
            elseif spec.key == "piece" then sim = Kept.start(o, { values = { piece = new.piece } }) end
        end
    end
    if id == "music" then sim = o.make() sim.t = 7.25 else for _i = 1, 30 do o.advance(sim, 1 / 60) end end
    local values = {} for k, v in pairs(o.values) do values[k] = v end
    local lines, scene = picture(sim)
    local record = Kept.leave(o, sim)
    check(record.data, id .. ": its moment can be kept")
    check(Kept.save(id, record), id .. " saved")
    launch(id) -- a new start: all its own tables are fresh
    check(id == "dioderectifier" or not same(o.values, values), id .. " starts with its first settings")
    sim = Kept.start(o, Kept.load(id))
    check(same(o.values, values), id .. ": the same settings")
    local lines2, scene2 = picture(sim)
    check(lines == lines2, id .. ": the same formulas")
    if id ~= "pendulums" then check(same(scene.shapes, scene2.shapes), id .. ": the same picture") end -- drawing a pendulum adds to its path
    if id ~= "music" then o.advance(sim, 1 / 60) check(true, id .. " goes on") end
    -- a moment of other settings, or a broken one, is not used
    record.sign, record.values = "other", {}
    launch(id) check(pcall(Kept.start, o, record), id .. ": another moment is left out")
    record.data = { nothing = 1 }
    launch(id)
    local fresh = Kept.leave(o, o.make())
    check(pcall(function() return picture(Kept.start(o, { values = {}, sign = fresh.sign, data = record.data })) end), id .. ": a broken moment starts anew")
end
os.execute("rm -r '" .. home .. "'")
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
