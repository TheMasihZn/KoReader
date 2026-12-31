-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/ipastream_test.lua   (run from the koreader root)
package.path = "frontend/?.lua;" .. package.path
local S = dofile("frontend/apps/kos/ipastream.lua")
local T = dofile("frontend/apps/kos/triggers.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

local st = S.new()
check("epoch", #S.apply(st, '{"epoch":1766246400000,"t":5021}') == 0 and st.run == 1)
local a = S.apply(st, '{"t":5400,"i":0,"p":["s","ɑ","l"]}')
check("append", #a == 3 and st.entries[3] == "l")
check("same line twice adds nothing", #S.apply(st, '{"t":5400,"i":0,"p":["s","ɑ","l"]}') == 0)
check("append more", #S.apply(st, '{"t":5600,"i":3,"p":["ɑ","m","|"]}') == 3)
check("text", S.text(st) == "s ɑ l ɑ m |")
check("revision", #S.apply(st, '{"t":5900,"r":[2,3],"p":["l","ɒ"]}') == 0 and S.text(st) == "s ɑ l ɒ ɑ m |")
check("bad line", #S.apply(st, 'garbage') == 0 and #S.apply(st, '{"t":1') == 0)
check("new run resets", (function() S.apply(st, '{"epoch":2,"t":0}'); return #st.entries == 0 end)())

-- triggers anywhere in continuous speech
local trig = { T.compile({ modality = "ipa", pattern = "s a l ɑ m", ["do"] = "app:x" }),
               T.compile({ modality = "ipa", pattern = "ʒ a ɾ", ["do"] = "builtin:dictation" }) }
local s2 = S.new()
S.apply(s2, '{"epoch":1,"t":0}')
local add = S.apply(s2, '{"t":1,"i":0,"p":["b","e","s","a","l","ɑː"]}')
check("no fire before the end", #S.match(trig, s2.entries, #add) == 0)
add = S.apply(s2, '{"t":2,"i":6,"p":["m","o"]}')
local f = S.match(trig, s2.entries, #add)
check("fires mid-speech, length mark ignored", #f == 1 and f[1]["do"] == "app:x")
add = S.apply(s2, '{"t":3,"i":8,"p":["t"]}')
check("does not fire again", #S.match(trig, s2.entries, #add) == 0)

-- keep only the last KEEP entries
local s3 = S.new()
S.apply(s3, '{"epoch":1,"t":0}')
for k = 0, 299 do S.apply(s3, string.format('{"t":%d,"i":%d,"p":["a"]}', k, k)) end
check("bounded", #s3.entries == S.KEEP and s3.base == 300 - S.KEEP)

-- poll: starts at the end, reads only whole lines
local path = os.tmpname()
local fh = io.open(path, "wb"); fh:write('{"epoch":1,"t":0}\n{"t":1,"i":0,"p":["x"]}\n'); fh:close()
local s4 = S.new()
check("first poll starts at end", S.poll(nil, path, s4) == 0)
fh = io.open(path, "ab"); fh:write('{"t":2,"i":1,"p":["y","z"]}\n{"t":3,"i":3,"p":["w"'); fh:close()
check("whole lines only", S.poll(nil, path, s4) == 2)
fh = io.open(path, "ab"); fh:write(']}\n'); fh:close()
check("rest of the line later", S.poll(nil, path, s4) == 1)
os.remove(path)

local s5 = S.new()
S.apply(s5, '{"t":1,"i":0,"p":["a","b","‖","c","|","d","‖","e"]}')
check("last finished utterance", S.lastUtterance(s5) == "c|d")
check("still speaking", S.lastUtterance(s5, true) == "e")
check("nothing said", S.lastUtterance(S.new()) == "")

print(string.format("ipastream: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
