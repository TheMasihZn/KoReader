-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Half-wave rectifier: source, series resistor, diode, load R parallel C.
Translated from translations/diodeRectifier/diodeRectifier.m; tests/kos/translationtest.lua compares both.

    local r = DiodeRectifier.run(DiodeRectifier.defaults())   -- r.t, r.vin, r.vout, r.id: lists of equal length
    DiodeRectifier.summary(r, p)                              -- mean and ripple of the last cycle (V), peak current (A)
]]
local Mat = require("apps/kos/mat")

local DiodeRectifier = {}

--- What can be changed, in the order shown. The screen makes its controls from this list.
DiodeRectifier.PARAMS = {
    { id = "Vp", title = "Source peak", unit = "V", value = 5, min = 0.1, max = 100 },
    { id = "f", title = "Frequency", unit = "Hz", value = 50, min = 1, max = 100000 },
    { id = "Rs", title = "Series resistor", unit = "Ω", value = 1, min = 0, max = 10000 },
    { id = "R", title = "Load resistor", unit = "Ω", value = 1000, min = 1, max = 1e7 },
    { id = "C", title = "Capacitor", unit = "F", value = 47e-6, min = 1e-12, max = 1 },
    { id = "Is", title = "Saturation current", unit = "A", value = 1e-12, min = 1e-18, max = 1e-3 },
    { id = "n", title = "Ideality factor", unit = "", value = 1, min = 1, max = 3 },
    { id = "T", title = "Temperature", unit = "K", value = 300, min = 100, max = 600 },
    { id = "cycles", title = "Cycles", unit = "", value = 4, min = 1, max = 20, whole = true },
    { id = "steps", title = "Steps per cycle", unit = "", value = 200, min = 20, max = 1000, whole = true },
}

function DiodeRectifier.defaults()
    local p = {}
    for _, d in ipairs(DiodeRectifier.PARAMS) do p[d.id] = d.value end
    return p
end

function DiodeRectifier.run(p)
    local q = 1.602176634e-19 -- elementary charge (C)
    local kB = 1.380649e-23 -- Boltzmann constant (J/K)
    local Vt = p.n * kB * p.T / q -- thermal voltage times ideality factor

    local t = Mat.linspace(0, p.cycles / p.f, p.cycles * p.steps + 1)
    local dt = t[2] - t[1]
    local vin, vout, id = {}, Mat.zeros(#t), Mat.zeros(#t)
    for k = 1, #t do vin[k] = p.Vp * math.sin(2 * math.pi * p.f * t[k]) end

    local v = 0 -- diode voltage, start value for Newton
    for k = 2, #t do
        -- backward Euler: vout = (vout_old + dt/C * i) / (1 + dt/(R*C))
        local a = 1 / (1 + dt / (p.R * p.C))
        local b = a * dt / p.C
        for _ = 1, 100 do
            local e = math.exp(v / Vt)
            local i = p.Is * (e - 1)
            local F = vin[k] - v - i * p.Rs - (a * vout[k - 1] + b * i)
            local dF = -1 - (p.Rs + b) * p.Is * e / Vt
            local dv = -F / dF
            if math.abs(dv) > 2 * Vt then dv = 2 * Vt * Mat.sign(dv) end -- a diode is steep: small steps only
            v = v + dv
            if math.abs(dv) < 1e-12 then break end
        end
        id[k] = p.Is * (math.exp(v / Vt) - 1)
        vout[k] = a * vout[k - 1] + b * id[k]
    end
    return { t = t, vin = vin, vout = vout, id = id }
end

function DiodeRectifier.summary(r, p)
    local last, from = {}, r.t[#r.t] - 1 / p.f
    for k = 1, #r.t do if r.t[k] >= from then last[#last + 1] = r.vout[k] end end
    return { mean = Mat.mean(last), ripple = Mat.max(last) - Mat.min(last), peak = Mat.max(r.id) }
end

return DiodeRectifier
