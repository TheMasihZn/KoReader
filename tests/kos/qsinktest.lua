-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Q sink: sink, keep on top, pinned moves with links, integral (lossless), png, undo, hand-sunk Q
local QSink = dofile("frontend/apps/kos/qsink.lua")
package.preload["apps/kos/qpixels"] = function() return dofile("frontend/apps/kos/qpixels.lua") end
local QPixels = require("apps/kos/qpixels")
local fs = dofile("tests/kos/memfs.lua")()
local root = "/sdcard/Q"
local function snapshot()
    local t = {}
    for p, v in pairs(fs.files) do t[p] = v end
    return t
end
-- an operating system as it is today
fs.write(root .. "/notes/plan.md", "plan\n@line that starts with at\n")
fs.write(root .. "/notes/nonl.txt", "no final newline")
fs.write(root .. "/blank.md", "\n")
fs.write(root .. "/empty.md", "")
fs.write(root .. "/img.bin", "\0\1\2binary")
fs.write(root .. "/.q/master.json", '{"instance":"Fold5"}')
fs.write(root .. "/koreader/settings.reader.lua", "return {}")
fs.write(root .. "/functions/a.function/a.description", "does a")
fs.write(root .. "/pinned.tsv", "target\tsource\tnote\nfunctions\t\tthe OS reads them every time\ndocs/CHECKLIST.md\t\n")
fs.write(root .. "/docs/CHECKLIST.md", "- [x] one\n")
local before = snapshot()

local rep = assert(QSink.sink(fs, root, { clock = "2026-12-23T04:00Z", version = "sink 1", png_over = 0,
    hash = function(s) return ("%08x"):format(#s) end }))
-- layout after the sink
assert(fs.kind("/sdcard/Q~") == nil, "temp folder gone")
assert(fs.read(root .. "/Q/notes/plan.md") == "plan\n@line that starts with at\n", "old OS is φ1")
assert(fs.read(root .. "/.q/master.json") and not fs.kind(root .. "/Q/.q"), ".q stays on top")
assert(fs.read(root .. "/koreader/settings.reader.lua") and not fs.kind(root .. "/Q/koreader"), "koreader stays on top")
assert(fs.read(root .. "/functions/a.function/a.description") == "does a", "pinned folder moved up")
assert(fs.read(root .. "/Q/functions.qlink") == "Q.functions\n", "link left behind")
assert(fs.read(root .. "/docs/CHECKLIST.md") and fs.read(root .. "/Q/docs/CHECKLIST.md.qlink"))
assert(not fs.kind(root .. "/Q/functions"), "moved, not copied")
assert(fs.read(root .. "/Q/.sealed") and fs.read(root .. "/span.tsv"):match("^0\tsink\t2026%-12%-23T04:00Z\tsink 1\n$"))
local map = fs.read(root .. "/pathMap.jsonl")
assert(map:find('"from":"Q","to":"Q.Q"', 1, true) and map:find('"from":"Q.Q.functions","to":"Q.functions"', 1, true))
assert(rep.png and #rep.pulled == 2)
-- the integral holds every file below, exactly
local integral = fs.read(root .. "/.integral")
assert(integral:match("^#!q 1 ∫Q clock=2026%-12%-23T04:00Z"))
local files, binary = QSink.readIntegral(integral)
assert(files["Q/notes/plan.md"] == "plan\n@line that starts with at\n")
assert(files["Q/notes/nonl.txt"] == "no final newline")
assert(files["Q/blank.md"] == "\n" and files["Q/empty.md"] == "")
assert(binary["Q/img.bin"] == "size=9\tmd5=00000009")
assert(files["Q/Q/notes/plan.md"] == nil and files["Q/functions.qlink"] == nil)
assert(QPixels.decode(fs.read(root .. "/.integral.png")) == integral, "image holds the same bytes")

-- second sink: the first level's integral is carried one level in
fs.write(root .. "/today.md", "new work\n")
assert(QSink.sink(fs, root, { clock = "2026-12-24", version = "sink 2", png_over = 10 ^ 9 }))
local files2 = QSink.readIntegral(fs.read(root .. "/.integral"))
assert(files2["Q/today.md"] == "new work\n" and files2["Q/Q/notes/plan.md"] == "plan\n@line that starts with at\n",
    "reading φ0/.integral = reading every level")
assert(files2["Q/functions/a.function/a.description"] == nil and fs.read(root .. "/functions/a.function/a.description"),
    "pinned stays on top across sinks")
assert(not fs.kind(root .. "/.integral.png"), "png only when large") -- old one moved into Q/

-- undo twice gives back exactly the start
assert(QSink.undo(fs, root))
assert(QSink.undo(fs, root))
assert(not QSink.undo(fs, root), "nothing left to undo")
for p, v in pairs(before) do assert(fs.files[p] == v, "restored " .. p) end
for p in pairs(fs.files) do assert(p:sub(1, #root + 1) ~= root .. "/" or before[p] or p == root .. "/.q/sink.log", "nothing extra after undo: " .. p) end
assert(fs.kind("/sdcard/Q~undone.1") and fs.kind("/sdcard/Q~undone.2"), "generated files kept aside, not deleted")
for p in pairs(fs.files) do assert(not (p:sub(1, #root + 1) == root .. "/" and p:find("qlink"))) end
assert(fs.kind("/sdcard/Q~undone.1/links") and fs.kind("/sdcard/Q~undone.2/top/.integral"))

-- refuses when Q~ exists
fs.mkdir("/sdcard/Q~")
assert(not QSink.sink(fs, root, {}))

-- a Q sunk by hand: integrate every level without moving anything
local hf = dofile("tests/kos/memfs.lua")()
hf.write("/m/Q/Q/old.md", "old\n"); hf.write("/m/Q/Q/Q/older.md", "older\n"); hf.write("/m/Q/top.md", "top\n")
local res = QSink.integrateAll(hf, "/m/Q", "c", nil, 10 ^ 9)
assert(res[0] and res[1] and not res[2])
local all = QSink.readIntegral(hf.read("/m/Q/.integral"))
assert(all["Q/old.md"] == "old\n" and all["Q/Q/older.md"] == "older\n" and all["top.md"] == nil)
assert(hf.read("/m/Q/Q/old.md") == "old\n", "nothing moved")
print("q sink ok")
