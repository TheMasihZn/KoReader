-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Q central: content-defined chunks, dedup store/restore, overlaps, master, shift (in-memory fs)
local C = dofile("frontend/apps/kos/qcentral.lua")
local files, dirs = {}, {}
local fs = {}
function fs.kind(p) return dirs[p] and "directory" or (files[p] and "file") or nil end
function fs.mkdir(p) dirs[p] = true end
function fs.read(p) return files[p] end
function fs.write(p, s) files[p] = s end
function fs.append(p, s) files[p] = (files[p] or "") .. s end
local function hash(s) -- test hash: two 31-bit polynomial sums, hex
    local a, b = 7, 13
    for i = 1, #s do local c = s:byte(i); a = (a * 31 + c) % 2147483647; b = (b * 131 + c) % 2147483629 end
    return ("%08x%08x"):format(a, b)
end
-- deterministic pseudo-random text
local seed = 12345
local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed end
local words = {}
for i = 1, 6000 do words[i] = string.char(97 + rnd() % 26, 97 + rnd() % 26, 97 + rnd() % 26) end
local base = table.concat(words, " ")

local cuts = C.chunk(base)
local total = 0
for _, c in ipairs(cuts) do total = total + c[2]; assert(c[2] <= C.MAX) end
assert(total == #base and #cuts > 3, "chunks cover the file")
for i = 1, #cuts - 1 do assert(cuts[i][2] >= C.MIN) end

local root = "/Q"
local r1, new1 = C.store(fs, root, "a/notes.md", base, hash)
assert(new1 == #r1)
-- the same text with a line inserted at the start: most chunks are reused
local edited = "a new first line\n" .. base
local r2, new2 = C.store(fs, root, "Q/notes-copy.md", edited, hash)
assert(new2 <= 2, "insert at start re-stores only the first chunk(s), got " .. new2)
assert(C.restore(fs, root, "a/notes.md") == base)
assert(C.restore(fs, root, "Q/notes-copy.md") == edited)
local ov, tot = C.overlaps({ ["a/notes.md"] = r1, ["Q/notes-copy.md"] = r2 })
assert(#ov >= #r1 - 2 and ov[1].files[1] == "Q/notes-copy.md" and ov[1].files[2] == "a/notes.md")
assert(tot.saved >= #base - C.MAX, "most of the copy is deduplicated: " .. tot.saved .. "/" .. #base .. " chunks " .. #r1 .. " new " .. new2)
assert(C.chunk("")[1] == nil and #C.chunk("abc") == 1)

-- master and shift
assert(C.master(fs, root) == nil)
assert(not C.signalShift(fs, root, "Fold5-koreader", 1, "Q", "2026-12-21"))
assert(C.claimMaster(fs, root, "Fold5-koreader", "2026-12-21") == "Fold5-koreader")
assert(C.claimMaster(fs, root, "Kindle-koreader") == "Fold5-koreader", "first master stays")
assert(C.signalShift(fs, root, "Fold5-koreader", 1, "Q", "2026-12-21", 'say "hi"'))
assert(C.signalShift(fs, root, "Fold5-koreader", 2, "Q/Q", "2026-12-22"))
assert(not C.signalShift(fs, root, "Kindle-koreader", 3, "Q/Q/Q"))
local s = C.currentShift(fs, root); assert(s.phi == 2 and s.active == "Q/Q")
files["/Q/.q/central.conf"] = "remote = gdrive\nroot_folder_id = abc123  \n"
local conf = C.conf(fs, root); assert(conf.remote == "gdrive" and conf.root_folder_id == "abc123")
print("q central ok")
-- temporal neighbours first
local fake = {
    { hash = "a", bytes = 100, files = { "x.md", "Q/Q/Q/y.md" } },
    { hash = "b", bytes = 10, files = { "Q/a.md", "Q/Q/b.md" } },
    { hash = "c", bytes = 5, files = { "Q/c.md", "Q/d.md" } },
}
local phiOf = dofile("frontend/apps/kos/qfractal.lua").phiOf
local adj = C.adjacent(fake, phiOf, 1)
assert(#adj == 2 and adj[1].hash == "c" and adj[2].hash == "b", "same level first, far apart dropped")
print("q central adjacent ok")
-- cleanup plan for offline devices: only older levels, only what the online node keeps
local man = {
    ["today.md"] = { md5 = "a", size = 10 },
    ["Q/old.pdf"] = { md5 = "b", size = 900 },
    ["Q/Q/older.md"] = { md5 = "c", size = 50 },
    ["Q/only-here.md"] = { md5 = "d", size = 70 },
    ["Q/used.md"] = { md5 = "e", size = 5 },
    [".q/ledger.tsv"] = { md5 = "f", size = 3 },
}
local online = { a = true, b = true, c = true, e = true, f = true }
local plan, freed = C.evictPlan(man, function(md5) return online[md5] end, { used = { ["Q/used.md"] = true } })
assert(#plan == 2 and plan[1].rel == "Q/old.pdf" and plan[2].rel == "Q/Q/older.md" and freed == 950, #plan)
print("q central evict plan ok")
