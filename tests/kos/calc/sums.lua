-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- For calctest: a calculation that knows nothing of UniOS.
local Sums = {}
function Sums.roots(n, rounds, progress)
    local s = 0
    for r = 1, rounds do
        progress(r - 1, rounds, "round " .. r)
        for i = 1, n do s = s + math.sqrt(i) end
    end
    return { sum = s, text = "سلام\0ok", list = { 1, 2, { true, false } } }
end
function Sums.fault() error("broken on purpose") end
return Sums
