-- Q fractal: levels, hops, sealing, append-only, lazy resolve, integrand (in-memory fs)
local F = dofile("frontend/apps/kos/qfractal.lua")
local files, dirs, reads = {}, {}, {}
local fs = {}
function fs.kind(p) return dirs[p] and "directory" or (files[p] and "file") or nil end
function fs.mkdir(p) dirs[p] = true end
function fs.read(p) reads[#reads + 1] = p; return files[p] end
function fs.append(p, s) files[p] = (files[p] or "") .. s end
function fs.size(p) return files[p] and #files[p] end
function fs.list(d)
    local out, seen = {}, {}
    for _, t in ipairs({ files, dirs }) do
        for p in pairs(t) do
            local name = p:sub(#d + 2):match("^([^/]+)")
            if p:sub(1, #d + 1) == d .. "/" and name and not seen[name] then seen[name] = true; out[#out + 1] = name end
        end
    end
    table.sort(out); return out
end

-- where Q lives
assert(F.koreaderDir({ data_dir = ".", cwd = "/mnt/us/koreader" }) == "/mnt/us/koreader")
assert(F.koreaderDir({ data_dir = "/sdcard/koreader" }) == "/sdcard/koreader")
dirs["/sdcard"] = true; dirs["/sdcard/Q"] = true
local r, why = F.resolveRoot(fs, { kodir = "/sdcard/koreader", home = "/sdcard" })
assert(r == "/sdcard/Q" and why == "legacy", "old Q keeps working")
dirs["/sdcard/koreader/Q"] = true
r, why = F.resolveRoot(fs, { kodir = "/sdcard/koreader", home = "/sdcard" })
assert(r == "/sdcard/koreader/Q" and why == "koreader", "new place wins once it exists")
assert(F.resolveRoot(fs, { kodir = "/x", setting = "/y/Q" }) == "/y/Q")

-- levels and descend
local root = "/mnt/us/koreader/Q"
dirs[root] = true
assert(#F.levels(fs, root) == 1 and F.active(fs, root).phi == 0)
files[root .. "/plan.md"] = "first plan"
local l1 = F.descend(fs, root, "2026-12-21", "update 1")
assert(l1.phi == 1 and l1.path == root .. "/Q")
files[l1.path .. "/notes.md"] = "second notes"
local l2 = F.descend(fs, root, "2026-12-22", "update 2")
files[l2.path .. "/now.md"] = "active desktop"
local lv = F.levels(fs, root)
assert(#lv == 3 and lv[1].sealed and lv[2].sealed and not lv[3].sealed)
assert(files[root .. "/span.tsv"]:match("^0\topen\t2026%-12%-21\tfirst level\n0\tseal\t2026%-12%-21\tupdate 1\n$"), files[root .. "/span.tsv"])

-- hops
assert(F.hops("plan.md") == 1 and F.hops("Q/notes.md") == 2 and F.hops("Q/Q/now.md") == 3)
assert(F.phiOf("Q/Q/now.md") == 2)

-- append-only on sealed levels
assert(F.canChange(fs, root, "Q/Q/now.md", "write"), "active level is read-write")
assert(not F.canChange(fs, root, "plan.md", "write"))
assert(not F.canChange(fs, root, "Q/notes.md", "delete"))
assert(F.canChange(fs, root, "Q/notes.md", "append"))
assert(not F.canChange(fs, root, "Q/photo.jpg", "append"))
assert(F.canChange(fs, root, ".q/ledger.tsv", "write"), ".q metadata is not limited")
assert(F.canChange(fs, root, "plan.md", "read"))

-- integrand and integral
local text, st = F.integrand(fs, root, 0)
assert(text:match("φ1 %(sealed%)") and text:match("φ2 %(active%)") and text:match("notes%.md") and text:match("active desktop"))
assert(st.files >= 2 and not st.truncated)
local small = select(2, F.integrand(fs, root, 0, 80)); assert(small.truncated)
F.appendIntegral(fs, root, 0, "summary A", "2026-12-22", 2)
F.appendIntegral(fs, root, 0, "summary B", "2026-12-23", 2)
local integ = files[root .. "/integral.md"]
assert(integ:find("summary A", 1, true) < integ:find("summary B", 1, true), "append-only, in order")

-- lazy resolve: stops at the first level that answers
reads = {}
local hit, hops = F.resolve(fs, root, function(_, integral) return integral and integral:find("summary A", 1, true) end)
assert(hit.phi == 0 and hops == 1)
for _, p in ipairs(reads) do assert(not p:find("/Q/Q/", 1, true), "deeper level not read") end
hit, hops = F.resolve(fs, root, function(level) return level.phi == 2 end)
assert(hit.phi == 2 and hops == 3)
hit, hops = F.resolve(fs, root, function() return false end)
assert(hit == nil and hops == 3)
print("q fractal ok")
