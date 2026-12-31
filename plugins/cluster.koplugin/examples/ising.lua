-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Ising's magnet: tiny magnets on a square grid, each likes to point as its neighbours do, heat shakes them. Every device takes one
-- temperature after another. Below 2.269 (Onsager's exact value) the grid stays magnetic by itself, above it does not.
-- N, SWEEPS and the list of temperatures decide how exact it is and how long it takes.
local N, SWEEPS = 48, 6000

return {
    inputs = function() local t = {} for i = 0, 23 do t[#t + 1] = 1.5 + i * 0.08 end return t end,
    run = function(T)
        math.randomseed(math.floor(T * 1000))
        local s, random = {}, math.random
        for i = 0, N * N - 1 do s[i] = 1 end
        local flip = { [4] = math.exp(-8 / T), [2] = math.exp(-4 / T) }
        local sum, n = 0, 0
        for sweep = 1, SWEEPS do
            for y = 0, N - 1 do
                local up, row, down = (y - 1) % N * N, y * N, (y + 1) % N * N
                for x = 0, N - 1 do
                    local e = s[row + x] * (s[up + x] + s[down + x] + s[row + (x - 1) % N] + s[row + (x + 1) % N])
                    if e <= 0 or random() < flip[e] then s[row + x] = -s[row + x] end
                end
            end
            if sweep > SWEEPS / 4 then
                local m = 0
                for i = 0, N * N - 1 do m = m + s[i] end
                sum, n = sum + math.abs(m) / (N * N), n + 1
            end
        end
        local exact = T < 2.269185 and (1 - math.sinh(2 / T) ^ -4) ^ (1 / 8) or 0
        return { T, sum / n, exact }
    end,
    finish = function(rows) table.insert(rows, 1, { "T", "|m|", "Onsager" }) return rows end,
}
