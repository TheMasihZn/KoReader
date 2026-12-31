-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Archimedes: volume (and density) of an object from what a kitchen scale or a hanging scale reads.
Written in Masih notation: full entity names, every product with ·, division as · 1/x.

Inputs (grams, g/cm³, ml):
    Mass_in_air              the object on the scale, dry
    Mass_apparent_in_water   the object hanging from the scale, fully under water
    Scale_reading_submerged  container of water on the scale, tared to 0, object hung in it on a thread
    Volume_overflowed        water that ran out of a full overflow can (ml = cm³)
    Density_water            0.997 g/cm³ at 25 °C, 1.000 at 4 °C

Outputs (cm³ unless said):
    A  Volume_object = Volume_overflowed
    B  Volume_object = (Mass_in_air − Mass_apparent_in_water) · 1/Density_water
    C  Volume_object = Scale_reading_submerged · 1/Density_water
    Density_object  = Mass_in_air · 1/Volume_object                      (from the first method with a value)
    Buoyant_Force   = Density_water · gravity · Volume_object             (newtons, SI units inside)

    Archimedes.compute(inputs) -> { A =, B =, C =, volume =, method =, density_object =, buoyant_force =, spread = }
spread = (largest − smallest) · 1/mean of the methods that have a value: how well they agree.
]]

local Archimedes = {}

Archimedes.GRAVITY = 9.81

Archimedes.INPUTS = {
    { id = "mass_air", name = "Mass_in_air", unit = "g", default = 0 },
    { id = "mass_water", name = "Mass_apparent_in_water", unit = "g", default = 0 },
    { id = "reading", name = "Scale_reading_submerged", unit = "g", default = 0 },
    { id = "overflow", name = "Volume_overflowed", unit = "ml", default = 0 },
    { id = "density_water", name = "Density_water", unit = "g/cm³", default = 0.997 },
}

Archimedes.FORMULAS = {
    "A: Volume_object = Volume_overflowed",
    "B: Volume_object = (Mass_in_air − Mass_apparent_in_water) · 1/Density_water",
    "C: Volume_object = Scale_reading_submerged · 1/Density_water",
    "Density_object = Mass_in_air · 1/Volume_object",
    "Buoyant_Force = Density_water · gravity · Volume_object",
}

function Archimedes.defaults()
    local t = {}
    for _, i in ipairs(Archimedes.INPUTS) do t[i.id] = i.default end
    return t
end

local function pos(x) x = tonumber(x); return x and x > 0 and x or nil end

function Archimedes.compute(inp)
    inp = inp or {}
    local rho = pos(inp.density_water) or 0.997
    local r = {}
    r.A = pos(inp.overflow)
    local ma, mw = tonumber(inp.mass_air) or 0, tonumber(inp.mass_water) or 0
    if ma > 0 and ma - mw > 0 then r.B = (ma - mw) * (1 / rho) end
    if pos(inp.reading) then r.C = inp.reading * (1 / rho) end
    for _, m in ipairs({ "C", "B", "A" }) do
        if r[m] then r.volume, r.method = r[m], m break end
    end
    if r.volume and ma > 0 then r.density_object = ma * (1 / r.volume) end
    if r.volume then
        -- g/cm³ -> kg/m³ is ·1000 ; cm³ -> m³ is ·1e-6
        r.buoyant_force = (rho * 1000) * Archimedes.GRAVITY * (r.volume * 1e-6)
    end
    local vals = {}
    for _, m in ipairs({ "A", "B", "C" }) do if r[m] then vals[#vals + 1] = r[m] end end
    if #vals >= 2 then
        local lo, hi, s = math.huge, -math.huge, 0
        for _, v in ipairs(vals) do lo = math.min(lo, v); hi = math.max(hi, v); s = s + v end
        r.spread = (hi - lo) * (1 / (s / #vals))
    end
    return r
end

--- One CSV line for the experiments log: time, inputs, results.
Archimedes.CSV_HEADER = "time,mass_air_g,mass_water_g,reading_g,overflow_ml,density_water,volume_cm3,method,density_object,buoyant_force_N"

function Archimedes.csvLine(inp, r, t)
    local function f(x) return x and string.format("%.4g", x) or "" end
    return table.concat({ os.date("!%Y-%m-%dT%H:%M:%SZ", t or os.time()), f(tonumber(inp.mass_air)), f(tonumber(inp.mass_water)),
        f(tonumber(inp.reading)), f(tonumber(inp.overflow)), f(tonumber(inp.density_water)), f(r.volume), r.method or "",
        f(r.density_object), f(r.buoyant_force) }, ",")
end

return Archimedes
