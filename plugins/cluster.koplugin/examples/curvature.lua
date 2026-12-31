-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Curvature of space-time around a mass, from the metric alone. The metric g is a tensor field; its derivatives are taken numerically,
-- and einsum does the rest: Christoffel symbols, the Riemann tensor, and its square K, the Kretschmann scalar.
-- For Schwarzschild's metric K is known exactly, 48 M² / r⁶, so every row shows how good the numbers are. Units with G = c = 1.
-- Put another metric into g to look at another space-time.
local M, H = 1, 1e-3 -- mass, step of the derivatives

local function g(x) -- x = t, r, theta, phi
    local r, s, f = x[2], math.sin(x[3]), 1 - 2 * M / x[2]
    return tensor.of{ { -f, 0, 0, 0 }, { 0, 1 / f, 0, 0 }, { 0, 0, r * r, 0 }, { 0, 0, 0, r * r * s * s } }
end

-- the derivative of a tensor field in every direction: one more index, the last
local function derivative(field, x)
    local d = {}
    for i = 1, 4 do
        local function at(k) local y = { unpack(x) } y[i] = y[i] + k * H return field(y) end
        d[i] = ((at(1) - at(-1)) * 8 - (at(2) - at(-2))) / (12 * H)
    end
    local shape = { unpack(d[1].shape) }
    shape[#shape + 1] = 4
    return tensor.new(shape, function(...)
        local at = { ... }
        return d[table.remove(at)]:get(unpack(at))
    end)
end

local function christoffel(x) -- G^a_bc = ½ g^ad (∂c g_db + ∂b g_dc - ∂d g_bc)
    local up, d = tensor.inverse(g(x)), derivative(g, x)
    return (tensor.einsum("ad,dbc->abc", up, d) + tensor.einsum("ad,dcb->abc", up, d) - tensor.einsum("ad,bcd->abc", up, d)) / 2
end

local function kretschmann(x)
    local G, d = christoffel(x), derivative(christoffel, x)
    -- R^a_bcd = ∂c G^a_db - ∂d G^a_cb + G^a_ce G^e_db - G^a_de G^e_cb
    local R = tensor.einsum("adbc->abcd", d) - tensor.einsum("acbd->abcd", d)
        + tensor.einsum("ace,edb->abcd", G, G) - tensor.einsum("ade,ecb->abcd", G, G)
    local low, up = g(x), tensor.inverse(g(x))
    local other = tensor.einsum("ae,bf,cg,dh,efgh->abcd", low, up, up, up, R)
    return tensor.einsum("abcd,abcd->", R, other)
end

return {
    inputs = function() local t = {} for i = 1, 60 do t[i] = 2.5 + i * 0.25 end return t end, -- radii, the horizon is at 2
    run = function(r)
        local k = kretschmann{ 0, r, 1.1, 0.3 }
        if type(k) == "table" then k = k[1] end
        return { r, k, 48 * M * M / r ^ 6 }
    end,
    finish = function(rows) table.insert(rows, 1, { "r", "K", "48 M²/r⁶" }) return rows end,
}
