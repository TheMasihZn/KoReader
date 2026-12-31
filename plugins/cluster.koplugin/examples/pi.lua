-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Pi as the sum 4 - 4/3 + 4/5 - …, a hundred pieces of a million terms each. Every device takes pieces until none is left.
return {
    inputs = function() local t = {} for i = 1, 100 do t[i] = i end return t end,
    run = function(k)
        local s = 0
        for i = (k - 1) * 1e6, k * 1e6 - 1 do s = s + (i % 2 == 0 and 4 or -4) / (2 * i + 1) end
        return s
    end,
    finish = function(results)
        local s = 0
        for _, v in ipairs(results) do s = s + v end
        return s
    end,
}
