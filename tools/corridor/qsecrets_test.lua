-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/qsecrets_test.lua   (run from the koreader-kos root)
local QTree = dofile("plugins/q.koplugin/qtree.lua")
local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end
for _i, p in ipairs({ "ai/gemini.key", "ai/gemini.prepay.key", "AI\\Gemini.KEY", "x/api.token",
    "ssh/id_rsa", "ssh/id_ed25519.pub", "proj/.env", "proj/.env.local", "creds/credentials.json", "ai/google.json", "packages/client_secret_12-ab.json",
    "certs/server.pem", "release.jks", "secrets/anything.txt", "apps/unios/.secrets/notes.md" }) do
    check("secret " .. p, QTree.isSecret(p))
end
for _i, p in ipairs({ "apps/unios/privd-start.sh", "notes/keys.md", "keyboard/layouts/fa.json",
    "voice/transcript.jsonl", "books/secret garden.epub", "secrets.md", "env/readme.txt", "a/b.keyboard" }) do
    check("not secret " .. p, not QTree.isSecret(p))
end
-- scan leaves secrets out of the manifest (and so out of the ledger)
local files = { ["ai/gemini.key"] = 10, ["notes/a.md"] = 5, ["secrets/x.txt"] = 3 }
local fs = {
    walk = function(_root, cb) for rel, size in pairs(files) do cb(rel, size, 1) end end,
    md5 = function(abs) return "m" .. abs end,
}
local m = QTree.scan(fs, "/q")
check("scan keeps notes", m["notes/a.md"] ~= nil)
check("scan drops key", m["ai/gemini.key"] == nil)
check("scan drops secrets dir", m["secrets/x.txt"] == nil)
-- a diary that UniOS writes itself starts a sync once an hour, not each time
do
    local size, cache = { ["logs/frames/a.jsonl"] = 10, ["masterRecord/a.record"] = 10, ["notes/a.md"] = 5 }, {}
    local reads = 0
    local dfs = { walk = function(_r, cb) for rel, s in pairs(size) do cb(rel, s, s) end end, md5 = function(abs) reads = reads + 1 return abs .. reads end }
    local first = QTree.scan(dfs, "/q", cache, 1000)
    for rel in pairs(size) do size[rel] = size[rel] + 1 end
    local soon = QTree.scan(dfs, "/q", cache, 1030)
    check("diaries as they were", soon["masterRecord/a.record"].md5 == first["masterRecord/a.record"].md5 and soon["logs/frames/a.jsonl"].size == 10)
    check("a note at once", soon["notes/a.md"].md5 ~= first["notes/a.md"].md5)
    check("nothing but the note changed", #QTree.diff(first, soon).updated == 1)
    local later = QTree.scan(dfs, "/q", cache, 4700)
    check("an hour later they go too", #QTree.diff(soon, later).updated == 2)
end
-- delta step scripts carry the excludes
local diff = { added = { { path = "notes/a.md" } }, updated = {} }
check("sh step excludes", QTree.renderUpdateStepSh(1, "t", "i", "f", diff):find('--exclude "*.key"', 1, true) ~= nil)
check("ps1 step excludes", QTree.renderUpdateStepPs1(1, "t", "i", "f", diff):find('--exclude "*.key"', 1, true) ~= nil)
print(string.format("qsecrets: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
