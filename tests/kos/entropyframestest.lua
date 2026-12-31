-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tests/kos/entropyframestest.lua [file.pdf]
package.path = "frontend/?.lua;" .. package.path
local E = require("apps/kos/entropyframes")
local function near(a, b) assert(math.abs(a - b) < 1e-9, a .. " is not " .. b) end
local c = E.chain({ { 0, 0 }, { 1, 0 }, { 1, 1 }, { 1, 1, 2 }, { 1, -1 } }, { "a", "b", "c", "d", "e" })
assert(#c == 3 and c.left_out == 2 and c.n == 3 and c[1].label == "b")
near(c[1].H, 0) near(c[2].H, 1) near(c[3].H, 1.5) near(c.max, math.log(3) / math.log(2))
assert(c[1].dS == nil) near(c[2].dS, 1) near(c[3].dS, 0.5)
near(math.deg(c[2].dTheta), 45)
local same = E.chain({ { 2, 1 }, { 4, 2 } })
near(same[2].dS, 0) assert(same[2].dTheta < 1e-6)
-- spreading: nothing gets lost, H never falls, all dS together are the last H
local s = E.chain(E.spread(33, 60))
assert(#s == 61)
local all = 0
for k, f in ipairs(s) do
    local sum = 0
    for _, p in ipairs(f.p) do sum = sum + p end
    near(sum, 1)
    if k > 1 then assert(f.dS >= 0) all = all + f.dS end
end
near(all, s[#s].H)
-- every offset in the table of the PDF points at its object
for _, chain in ipairs({ s, c, E.chain({ { 5 } }) }) do
    local pdf = E.pdf(chain, "a (test) \\ é", 1.2)
    local start = tonumber(pdf:match("startxref\n(%d+)"))
    assert(pdf:sub(start + 1, start + 4) == "xref")
    local i = 0
    for at in pdf:sub(start):gmatch("(%d+) 00000 n") do i = i + 1 assert(pdf:sub(tonumber(at) + 1):match("^" .. i .. " 0 obj")) end
    local _, pages = pdf:gsub("/Type /Page ", "")
    assert(pages == #chain and not pdf:find("nan", 1, true) and not pdf:find("inf", 1, true))
end
if arg[1] then local f = io.open(arg[1], "wb") f:write(E.pdf(s, "a sharp state spreads (Markov chain)", 1.3)) f:close() end
print("entropyframestest: ok")
