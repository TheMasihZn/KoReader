-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- PROF=1: where the CPU time goes, per measured scenario
local ok, P = pcall(require, "jit.profile")
if not ok then io.stderr:write("BENCH noprofile ", tostring(P), "\n") return nil end
local M = {}
function M.start() M.self, M.incl, M.n = {}, {}, 0
  P.start("fi1", function(th, samples, vm)
    M.n = M.n + samples
    local st = P.dumpstack(th, "pF;", 40)
    local first, seen = true, {}
    for fr in st:gmatch("[^;]+") do fr = fr:gsub("^.*/frontend/", ""):gsub("^frontend/","")
      if first then local k = fr .. " [" .. vm .. "]" M.self[k] = (M.self[k] or 0) + samples first = false end
      if not seen[fr] then seen[fr] = true M.incl[fr] = (M.incl[fr] or 0) + samples end end end) end
function M.stop(name, times) P.stop() for _, w in ipairs{ "self", "incl" } do local l = {} for k, v in pairs(M[w]) do l[#l + 1] = { k, v } end
    table.sort(l, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(w == "self" and 12 or 32, #l) do io.stderr:write(("BENCH PROF %s %s %.1f%% %s\n"):format(name, w, l[i][2] * 100 / M.n, l[i][1])) end end end
return M
