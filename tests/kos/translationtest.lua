-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Programs translated from MATLAB against the original: same inputs, same numbers.
    luajit tests/kos/translationtest.lua             against the saved numbers (no Octave needed)
    luajit tests/kos/translationtest.lua --octave    against GNU Octave, now; also writes the saved numbers again
Method: functions/translateProgram.function.
]]
package.path = "frontend/?.lua;" .. package.path
local JSON = require("apps/kos/qstate")
local Mat = require("apps/kos/mat")
local Rectifier = require("apps/kos/dioderectifier")

local OCTAVE = arg[1] == "--octave"
local TOLERANCE = 1e-9 -- largest allowed difference, relative to the largest value of that series
local CASES = "functions/translateProgram.function/translateProgram"
local SAVED = "translations/diodeRectifier/expected.json"

local function octave(code)
    local name = os.tmpname()
    local f = assert(io.open(name, "w"))
    f:write("addpath translations/diodeRectifier\n", code)
    f:close()
    local pipe = assert(io.popen("octave-cli --no-gui --quiet " .. name))
    local text = pipe:read("*a")
    pipe:close()
    os.remove(name)
    return text
end

local function read(path)
    local f = assert(io.open(path, "rb"))
    local text = f:read("*a")
    f:close()
    return text
end
local function write(path, text)
    local f = assert(io.open(path, "wb"))
    f:write(text)
    f:close()
end

---------------------------------------------------------------- 1. MATLAB's own arithmetic, bit for bit
local calls = {}
for line in read(CASES .. ".input"):gmatch("[^\n]+") do calls[#calls + 1] = line end

local function text(v)
    if type(v) == "number" then v = { v } end
    local out = {}
    for i, x in ipairs(v) do out[i] = ("%.17g"):format(x) end
    return "[" .. table.concat(out, ",") .. "]"
end
local function here(call)
    local name, args = call:match("^(%w+)(%b())$")
    args = args:sub(2, -2):gsub("%[", "{"):gsub("%]", "}"):gsub("NaN", "0/0")
    return text(Mat[name]((loadstring or load)("return " .. args)()))
end
if OCTAVE then
    local code = {}
    for _, call in ipairs(calls) do
        local m = call:gsub("^colon%((.-), (.-), (.-)%)$", "colon(%1, %2, %3)")
        code[#code + 1] = ("v = %s; printf('[%%s]\\n', strjoin(arrayfun(@(x) sprintf('%%.17g', x), v, 'UniformOutput', false), ','));"):format(m)
    end
    write(CASES .. ".output", octave(table.concat(code, "\n") .. "\n"))
end
local n = 0
for want in read(CASES .. ".output"):gmatch("[^\n]+") do
    n = n + 1
    local got = here(calls[n])
    assert(got == want, ("%s\n got %s\nwant %s"):format(calls[n], got, want))
end
assert(n == #calls)

---------------------------------------------------------------- 2. the program: every point of every series
local RUNS = {
    {},
    { C = 1e-9 },                                   -- hardly any smoothing
    { Rs = 0, C = 1e-3, R = 50 },                   -- hard, short current pulses
    { Vp = 0.3, Is = 1e-6 },                        -- the diode hardly opens
    { f = 20000, C = 1e-7, n = 2, T = 400, cycles = 6 },
    { Vp = 80, Is = 1e-15, steps = 50, cycles = 2 },
}
local SERIES = { "t", "vin", "vout", "id" }
local STRIDE = 7 -- the saved file keeps every 7th point

local function params(change)
    local p = Rectifier.defaults()
    for k, v in pairs(change) do p[k] = v end
    return p
end

local want
if OCTAVE then
    local code = {}
    for _, change in ipairs(RUNS) do
        local fields = {}
        for _, d in ipairs(Rectifier.PARAMS) do
            fields[#fields + 1] = ("'%s', %.17g"):format(d.id, params(change)[d.id])
        end
        code[#code + 1] = ("[t, vin, vout, id] = diodeRectifier(struct(%s));"):format(table.concat(fields, ", "))
        code[#code + 1] = "for s = {t, vin, vout, id}, printf('%.17g ', s{1}); printf('\\n'); end"
    end
    want = {}
    local lines = octave(table.concat(code, "\n") .. "\n"):gmatch("[^\n]+")
    for r = 1, #RUNS do
        want[r] = {}
        for _, name in ipairs(SERIES) do
            local v = {}
            for x in lines():gmatch("%S+") do v[#v + 1] = assert(tonumber(x)) end
            want[r][name] = v
        end
    end
else
    want = JSON.decode(read(SAVED))
end

local worst, points = 0, 0
for r, change in ipairs(RUNS) do
    local got = Rectifier.run(params(change))
    for _, name in ipairs(SERIES) do
        local expected, step = want[r][name], OCTAVE and 1 or STRIDE
        assert(#expected == math.floor((#got[name] - 1) / step) + 1, "number of points of " .. name)
        local size = 0
        for _, x in ipairs(expected) do size = math.max(size, math.abs(x)) end
        for i, x in ipairs(expected) do
            local difference = math.abs(got[name][(i - 1) * step + 1] - x) / size
            assert(difference <= TOLERANCE, ("run %d, %s point %d: difference %g"):format(r, name, i, difference))
            worst, points = math.max(worst, difference), points + 1
        end
    end
end
if OCTAVE then
    for r in ipairs(RUNS) do
        for _, name in ipairs(SERIES) do
            local few = {}
            for i = 1, #want[r][name], STRIDE do few[#few + 1] = want[r][name][i] end
            want[r][name] = few
        end
    end
    write(SAVED, JSON.encode(want) .. "\n")
end
print(("translation ok: %d calls equal, %d points, largest difference %.1e"):format(n, points, worst))
