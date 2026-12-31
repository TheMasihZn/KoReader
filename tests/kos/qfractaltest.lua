-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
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

-- where Q lives (since 2026-12-22: Q at the storage root, KOReader inside it)
assert(F.koreaderDir({ data_dir = ".", cwd = "/mnt/us/Q/koreader" }) == "/mnt/us/Q/koreader")
assert(F.koreaderDir({ data_dir = "/sdcard/koreader" }) == "/sdcard/koreader")
local r, why = F.resolveRoot(fs, { kodir = "/mnt/us/Q/koreader", home = "/mnt/us" })
assert(r == "/mnt/us/Q" and why == "around koreader")
dirs["/sdcard"] = true; dirs["/sdcard/Q"] = true
r, why = F.resolveRoot(fs, { kodir = "/sdcard/koreader", home = "/sdcard" })
assert(r == "/sdcard/Q" and why == "root", "Q at the root")
dirs["/x/koreader/Q"] = true
r, why = F.resolveRoot(fs, { kodir = "/x/koreader", home = "/y" })
assert(r == "/x/koreader/Q" and why == "inside koreader", "21 Dec layout still found")
r, why = F.resolveRoot(fs, { kodir = "/z/koreader", home = "/z" })
assert(r == "/z/Q" and why == "new")
assert(F.resolveRoot(fs, { kodir = "/x", setting = "/y/Q" }) == "/y/Q")

-- levels: φ0 is the current OS, inner levels are older and sealed
local root = "/mnt/us/Q"
dirs[root] = true; dirs[root .. "/Q"] = true; dirs[root .. "/Q/Q"] = true
files[root .. "/plan.md"] = "first plan"
files[root .. "/Q/notes.md"] = "second notes"
files[root .. "/Q/Q/old.md"] = "oldest"
local lv = F.levels(fs, root)
assert(#lv == 3 and not lv[1].sealed and lv[2].sealed and lv[3].sealed)
assert(F.active(fs, root).phi == 0 and F.active(fs, root).path == root)

-- hops
assert(F.hops("plan.md") == 1 and F.hops("Q/notes.md") == 2 and F.hops("Q/Q/now.md") == 3)
assert(F.phiOf("Q/Q/now.md") == 2)

-- append-only on sealed levels
assert(F.canChange(fs, root, "plan.md", "write"), "φ0 is read-write")
assert(not F.canChange(fs, root, "Q/Q/old.md", "write"))
assert(not F.canChange(fs, root, "Q/notes.md", "delete"))
assert(F.canChange(fs, root, "Q/notes.md", "append"))
assert(not F.canChange(fs, root, "Q/photo.jpg", "append"))
assert(F.canChange(fs, root, ".q/ledger.tsv", "write"), ".q metadata is not limited")
assert(F.canChange(fs, root, "plan.md", "read"))

-- integrand (for a model's summary)
local text, st = F.integrand(fs, root, 0)
assert(text:match("φ1 %(sealed%)") and text:match("notes%.md") and text:match("oldest"))
assert(st.files >= 2 and not st.truncated)
local small = select(2, F.integrand(fs, root, 0, 80)); assert(small.truncated)
F.appendIntegral(fs, root, 0, "summary A", "2026-12-22", 2)
F.appendIntegral(fs, root, 0, "summary B", "2026-12-23", 2)
local integ = files[root .. "/.integral"]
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
