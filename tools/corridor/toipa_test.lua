-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests for frontend/apps/kos/toipa.lua.  Run: texlua tools/corridor/toipa_test.lua
package.path = "frontend/?.lua;" .. package.path
local T = require("apps/kos/toipa")
local lfs = require("lfs")
local failures, count = 0, 0
local function check(cond, msg) count = count + 1; if not cond then failures = failures + 1; print("FAIL: " .. msg) end end
local q = os.tmpname(); os.remove(q); lfs.mkdir(q); lfs.mkdir(q .. "/lexicons")
local f = io.open(q .. "/lexicons/pes.lexicon.tsv", "wb"); f:write("سلام\t/sælɒːm/\nخوبی\t/xuːbiː/\n"); f:close()
f = io.open(q .. "/lexicons/eng.lexicon.tsv", "wb"); f:write("hello\t/həˈɫoʊ/, /hɛˈɫoʊ/\n"); f:close()
local lex = T.load(q)
check(T.convert("سلام، خوبی؟", lex) == "sælɒːm، xuːbiː؟", "Persian words to IPA, punctuation kept: " .. T.convert("سلام، خوبی؟", lex))
check(T.convert("Hello Masih", lex) == "həˈɫoʊ ⟨Masih⟩", "first pronunciation; unknown word kept in ⟨⟩")
os.execute("rm -rf '" .. q .. "'")
print(string.format("toipa: %d checks, %d failures", count, failures))
os.exit(failures == 0 and 0 or 1)
