-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/voicecompose_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
package.loaded["apps/kos/qtsv"] = dofile("frontend/apps/kos/qtsv.lua")
local QTsv = package.loaded["apps/kos/qtsv"]
package.loaded["apps/kos/arabicroot"] = dofile("frontend/apps/kos/arabicroot.lua")
package.loaded["apps/kos/vocalize"] = dofile("frontend/apps/kos/vocalize.lua")
local VC = dofile("frontend/apps/kos/voicecompose.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

local tmp = os.tmpname(); os.remove(tmp)
QTsv.mkdirs(tmp)
local q = tmp

-- TSV: header, escapes, append-only
local path = q .. "/t.tsv"
check("ensure creates", QTsv.ensure(path, { "id", "text" }))
check("ensure keeps", not QTsv.ensure(path, { "id", "text" }))
QTsv.append(path, { "id", "text" }, { id = "1", text = "a\tb\nc\\d" })
QTsv.append(path, { "id", "text" }, { id = "2", text = "خوب" })
local rows, header = QTsv.read(path)
check("header", header[1] == "id" and header[2] == "text")
check("escaped round trip", rows[1].text == "a\tb\nc\\d")
check("utf-8", rows[2].text == "خوب")

-- seed: glossary with his terms, references with headers only
VC.seed(q)
local glossary, refs = VC.load(q)
check("glossary seeded", #glossary == #VC.SEED_TERMS)
check("واج is an Arabic loanword in Persian", glossary[1].term == "واج" and glossary[1].origin == "ar")
check("refs empty", #refs == 0)
for _, k in ipairs(VC.REF_KINDS) do
    local _, h = QTsv.read(q .. "/refs/" .. k .. ".tsv")
    check(k .. " header", h and h[1] == "id" and h[2] == "text" and h[3] == "ipa" and h[8] == "added")
end
VC.seed(q)
check("seed never duplicates", #(select(1, VC.load(q))) == #VC.SEED_TERMS)

-- a quoted proverb
QTsv.append(q .. "/refs/proverbs.tsv", VC.REF_HEADER,
    { id = "p1", text = "دیر رسیدن بهتر از هرگز نرسیدن است", ipa = "dirresidæn", language = "fa", added = "2026-12-20" })
glossary, refs = VC.load(q)
local raw = "اِ... اِ... واج رو باید باید اپند کنیم، دیر رسیدن بهتر از هرگز نرسیدن است"
local used = VC.usedTerms(glossary, raw, "")
check("terms found", table.concat(used, ",") == "واج,اپند")
local hits = VC.matchRefs(refs, raw, "")
check("reference found by text", #hits == 1 and hits[1].kind == "proverbs")
check("reference found by IPA", #VC.matchRefs(refs, "", "xx dirresidæn yy") == 1)

local prompt = VC.prompt("vɑdʒ ro bɑjæd æpend konim ‖", raw, used, hits)
check("prompt keeps terms", prompt:find("واج | اپند", 1, true) ~= nil)
check("prompt tags the reference", prompt:find("[ref:proverbs:p1]", 1, true) ~= nil)
check("prompt carries the IPA", prompt:find("IPA: vɑdʒ", 1, true) ~= nil)

check("good suggestion passes", VC.check("واج را باید اپند کنیم. دیر رسیدن بهتر از هرگز نرسیدن است [ref:proverbs:p1]", used, hits))
local ok, missing = VC.check("فونم را باید اضافه کنیم.", used, hits)
check("a replaced term is refused", not ok and missing[1] == "واج" and missing[2] == "اپند")

-- compose with a stub model (no backend announced: local)
local r = VC.compose(q, "vɑdʒ", raw, { ask = function(p) return "واج را باید اپند کنیم. دیر رسیدن بهتر از هرگز نرسیدن است" end, self_id = "fold" })
check("local compose", r.via == "local" and r.text ~= nil)
local bad = VC.compose(q, "vɑdʒ", raw, { ask = function() return "something else" end, self_id = "fold" })
check("bad suggestion withheld, raw kept", bad.text == nil and bad.raw == raw and #bad.missing > 0)
VC.record(q, "fold", r)
check("record written", io.open(q .. "/voice/composed/fold.jsonl", "rb") ~= nil)
check("words of what he said are in the lexicon", io.open(q .. "/voice/lexicon.tsv", "rb") ~= nil)
check("glossary term got its vowels", (select(1, VC.load(q)))[1].ipa ~= nil and (select(1, VC.load(q)))[1].ipa ~= "")

-- JSON bits
check("chat answer", VC.chatAnswer('{"choices":[{"message":{"role":"assistant","content":"سلام \\"x\\"\\n"}}]}') == 'سلام "x"\n')
check("chat answer \\u", VC.chatAnswer('{"choices":[{"message":{"content":"\\u0648\\u0627\\u062c"}}]}') == "واج")
check("chat body escapes", VC.chatBody('a "b"\n'):find('a \\"b\\"\\n', 1, true) ~= nil)

-- backends: freshest with the capability, stale ones ignored
local now = 1000000
local list = {
    VC.announcement("pc-emulator", { "llm", "ipa-heavy" }, now - 10),
    VC.announcement("old-pc", { "llm" }, now - 5000),
    VC.announcement("tablet", { "ipa-heavy" }, now - 1),
}
check("pick backend", VC.pickBackend(list, "llm", now) == "pc-emulator")
check("stale ignored", VC.pickBackend({ list[2] }, "llm", now) == nil)
check("capability", VC.pickBackend(list, "ipa-heavy", now) == "tablet")

-- jobs through Q: a phone queues, the backend answers
local has_lfs = true -- listDir falls back to the shell
VC.announce(q, "pc-emulator", { "llm" })
local queued = VC.compose(q, "vɑdʒ", raw, { self_id = "fold", ask = function() error("must not ask locally") end })
check("queued to the backend", queued.via:match("^queued:") ~= nil)
local job = io.open(q .. "/.sync/jobs/" .. queued.job .. ".json", "rb")
check("job file", job ~= nil)
if job then
    local text = job:read("*a"); job:close()
    check("job carries the prompt", VC.jsonString(text, "prompt"):find("IPA: vɑdʒ", 1, true) ~= nil)
end
if has_lfs then
    local served = VC.serveJobs(q, function(p) return "واج را اپند کن" end)
    check("backend answered", served == 1)
    check("only once", VC.serveJobs(q, function() return "x" end) == 0)
else
    print("(lfs not available: serveJobs not exercised)")
end

if package.config:sub(1, 1) == "\\" then os.execute('rmdir /s /q "' .. tmp:gsub("/", "\\") .. '"') else os.execute('rm -rf "' .. tmp .. '"') end
print(string.format("voicecompose: %d checks, %d failed", checks, failures))
os.exit(failures == 0 and 0 or 1)
