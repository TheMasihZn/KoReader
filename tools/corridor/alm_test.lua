-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Run from the repository root: luajit tools/corridor/alm_test.lua
-- ALM without a model, its chronicle, the files it finds, and what its windows do.
package.path = "frontend/?.lua;" .. package.path
local checks, failed = 0, 0
local function check(ok, what) checks = checks + 1; if not ok then failed = failed + 1; print("FAIL " .. what) end end
local function write(path, text, mode) local f = assert(io.open(path, mode or "wb")); f:write(text); f:close() end
local function read(path) local f = io.open(path, "rb"); if not f then return "" end; local t = f:read("*a"); f:close(); return t end
local tmp = os.tmpname(); os.remove(tmp)
os.execute("mkdir -p " .. tmp .. "/voice " .. tmp .. "/inbox/deep " .. tmp .. "/.q")

---------------------------------------------------------------- the 302 answers
local AlmAnswers = require("apps/kos/almanswers")
local CSV = "plugins/alm.koplugin/source.csv"
check(not read(CSV):find('"'), "no quoted fields, so a comma always separates")
local answers = assert(AlmAnswers.load(CSV))
check(#answers.order == 302 and answers.order[1] == 1 and answers.order[302] == 603, "302 answers, 1..603")
local complete = true
for _, n in ipairs(answers.order) do
    local a = answers:at(n)
    if n % 2 == 0 or not (a.value and a.value >= -1 and a.value <= 2) or a.verse == "" or a.verdict == "" then complete = false end
end
check(complete, "every answer has a value, a verse and a verdict")
check(answers:draw(function() return 0 end).index == 1 and answers:draw(function() return 301 end).index == 603
    and answers:draw(function() return 302 end).index == 1, "the draw reaches both ends")
local seen, kinds = {}, 0
for _ = 1, 400 do local n = answers:draw().index; if not seen[n] then seen[n] = true; kinds = kinds + 1 end end
check(kinds > 150, "the system's random numbers spread out, got " .. kinds)
check(answers:step(1, -1) == nil and answers:step(603, 1) == nil and answers:step(1, 1).index == 3, "previous and next")
check(AlmAnswers.load(tmp .. "/none.csv") == nil, "a missing table is an error, not a crash")

---------------------------------------------------------------- the chronicle
local Chronicle = require("apps/kos/chronicle")
package.loaded["datastorage"] = { getSettingsDir = function() return tmp end }
local path = Chronicle.path(tmp, "SM-F946B/../x")
check(path == tmp .. "/alm/SM-F946B____x.chronicle.jsonl", "one file per device, inside Q/alm: " .. path)
local function makePath(p) os.execute("mkdir -p '" .. p .. "'") end
local transcript = tmp .. "/voice/transcript.jsonl"
write(transcript, '{"ts":"2026-12-22T10:00:00.500Z","text":"an hour ago"}\n'
    .. '{"ts":"2026-12-22T10:55:00.100Z","source":"mic","text":"سلام \\"دنیا\\""}\n'
    .. '{"ts":"2026-12-22T10:56:00Z","text":"second"}\n{"ts":"2026-12-22T10:5')
local now = 1797937200 -- 2026-12-22T11:00:00Z
check(Chronicle.now(now) == "2026-12-22T11:00:00Z", "clock of the test")
local h = Chronicle.heard(tmp, path, now)
check(h and h.text == 'سلام "دنیا"\nsecond' and h.from == "2026-12-22T10:55:00.100Z", "first time: the last ten minutes, half a line ignored")
assert(Chronicle.append(path, { kind = "ask", heard = h.text, heard_from = h.from, heard_to = h.to, index = 5, files = { "/a", 'b"' } }, makePath))
local before = read(path)
check(Chronicle.heard(tmp, path, now) == nil, "nothing is heard twice")
write(transcript, '{"ts":"2026-12-22T10:5\n{"ts":"2026-12-22T10:56:00.250Z","text":"later"}\n', "ab")
h = Chronicle.heard(tmp, path, now)
check(h and h.text == "later", "times with and without milliseconds sort together")
assert(Chronicle.append(path, { kind = "note", index = 5, note = "a\nb" }))
check(read(path):sub(1, #before) == before, "append-only")
local entries = Chronicle.read(path)
check(#entries == 2 and entries[1].index == 5 and entries[2].note == "a\nb", "read back")
check(Chronicle.append("/proc/none/x.jsonl", {}) == nil, "an unwritable chronicle is reported")

---------------------------------------------------------------- new files (lfs from the shell)
local function lines(cmd) local p = io.popen(cmd); local o = {}; for l in p:lines() do o[#o + 1] = l end; p:close(); return o end
local lfs = {
    dir = function(d) local l, i = lines("ls -a '" .. d .. "'"), 0; return function() i = i + 1; return l[i] end end,
    attributes = function(p)
        local s = lines("stat -c '%F|%Y' '" .. p .. "' 2>/dev/null")[1]
        if not s then return nil end
        return { mode = s:match("^dir") and "directory" or "file", modification = tonumber(s:match("|(%d+)")) }
    end,
}
write(tmp .. "/inbox/deep/new.md", "x"); write(tmp .. "/old.md", "x"); write(tmp .. "/.q/meta", "x")
os.execute("touch -d @1000 " .. tmp .. "/old.md")
local found = Chronicle.newFiles(tmp, 5000, lfs)
check(#found == 1 and found[1].path == tmp .. "/inbox/deep/new.md", "only the new file, not the speech store or ALM's own")
check(#Chronicle.newFiles(tmp, 5000, lfs, 1) == 0, "stops at its limit")

---------------------------------------------------------------- the picker
local FilePicker = require("apps/kos/filepicker")
local word, paths = FilePicker.parse("done\n/a b.txt\n/c")
check(word == "done" and #paths == 2 and paths[1] == "/a b.txt", "chosen files")
word, paths = FilePicker.parse("done"); check(word == "done" and #paths == 0, "closed without a choice")
check(FilePicker.parse("waiting") == "waiting", "still open")

---------------------------------------------------------------- the plugin
local shown, sent, switch, code = {}, nil, true, 200
local function stub(name, value) package.loaded[name] = value end
stub("gettext", function(s) return s end)
stub("ffi/util", { template = function(t, ...)
    local a = { ... }
    return (t:gsub("%%(%d)", function(n) return tostring(a[tonumber(n)]) end))
end })
local actions = {}
stub("dispatcher", { registerAction = function(_s, id) actions[id] = true end })
local function widget(kind) return { new = function(_s, o)
    o.kind = kind
    o.getInputText = function(self) return self.input or "" end
    o.addTextToInput = function(self, t) self.input = (self.input or "") .. t end
    o.onShowKeyboard = function() end
    return o
end } end
stub("ui/widget/infomessage", widget("info")); stub("ui/widget/inputdialog", widget("input")); stub("ui/widget/textviewer", widget("viewer"))
stub("ui/widget/buttondialog", widget("buttons"))
stub("ui/uimanager", { show = function(_s, w) shown[#shown + 1] = w end, close = function() end, forceRePaint = function() end,
    nextTick = function(_s, f) f() end, scheduleIn = function(_s, _t, f) f() end })
stub("ui/widget/container/widgetcontainer", { extend = function(_s, o)
    o.__index = o
    o.new = function(self, x) setmetatable(x, self); x:init(); return x end
    return o
end })
stub("logger", { warn = function() end })
stub("json", { encode = function(t) sent = t; return "{}" end,
    decode = function() return { choices = { { message = { content = "Rome" } } } } end })
stub("socket.http", { request = function(r) r.sink("x"); return code == 200 and 1 or nil, code end })
stub("ltn12", { source = { string = function() end }, sink = { table = function(t) return function(c) t[#t + 1] = c end end } })
stub("socket", { skip = function(n, ...) return select(n + 1, ...) end })
stub("socketutil", { set_timeout = function() end, reset_timeout = function() end })
stub("apps/kos/services", { enabled = function() return switch end })
stub("device", { model = "Fold", isAndroid = function() return true end })
stub("util", { makePath = makePath })
stub("libs/libkoreader-lfs", lfs)
local opened
stub("apps/filemanager/filemanagerutil", { openFile = function(_ui, p) opened = p end })
local settings = { q_root = tmp }
G_reader_settings = { readSetting = function(_s, k) return settings[k] end,
    saveSetting = function(_s, k, v) settings[k] = v end, delSetting = function(_s, k) settings[k] = nil end }
require("apps/kos/localmodel")._device = { status = function() return "ready" end, start = function() end, stop = function() end }
local menu = {}
local alm = dofile("plugins/alm.koplugin/main.lua"):new{ ui = { menu = { registerToMainMenu = function() end } } }
alm:addToMainMenu(menu)
check(actions.alm_ask and actions.alm_run_script and actions.alm_reset, "old and new gesture actions")

local function top() return shown[#shown] end
local function press(w, text)
    for _, row in ipairs(w.buttons or w.buttons_table) do for _, b in ipairs(row) do
        if b.text:find(text, 1, true) and b.enabled ~= false then b.callback(); return true end
    end end
    return false
end
local mine = Chronicle.path(tmp, "Fold")
local function last() local e = Chronicle.read(mine); return e[#e], #e end

write(transcript, '{"ts":"' .. Chronicle.now() .. '","text":"should I go"}\n', "ab")
alm:onAlmWindow()
check(top().title == "Ask ALM" and press(top(), "What I said") and top().input:find("should I go"), "what was said goes into the field")
top().input = "  \n"
check(press(top(), "Ask"), "ask with an empty field")
check(top().title:find("^ALM #"), "empty field: ALM answers")
local e = last()
check(e and e.by == "alm" and e.heard == "should I go" and e.q == nil and sent == nil, "kept by itself with what was heard, no model asked")
local first = tonumber(top().title:match("%d+"))
if press(top(), first < 603 and "Next" or "Previous") then
    check(tonumber(top().title:match("%d+")) == first + (first < 603 and 2 or -2), "next answer")
end
press(top(), "Save"); top().input = "my note"; press(top(), "Save")
check(last().kind == "note" and last().note == "my note", "a note is a new line")

alm:onAlmAsk("capital of Italy?")
check(top().kind == "viewer" and top().text == "Rome" and last().by == "model" and last().q == "capital of Italy?", "the model answers and is kept")

code = "connection refused"
alm:onAlmAsk("again?")
check(top().title:find("^ALM #") and top().text:find("connection refused") and last().why:find("connection refused"),
    "connection refused: the first ALM answers and says why")
code = 200
check(press(top(), "Ask the model again") and top().text == "Rome", "the model can be asked again")
switch, sent = false, nil
alm:onAlmAsk("off?")
check(top().title:find("^ALM #") and sent == nil, "LLM switched off: still an answer, nothing sent")
switch = true

local note, picture = tmp .. "/inbox/plan.md", tmp .. "/inbox/p.png"
write(note, string.rep("آ", 5000)); write(picture, "\137PNG\0\0")
FilePicker.bridge = { open = function(folder) check(folder == tmp .. "/alm/files", "copies go to Q/alm/files"); return "waiting" end,
    state = function() return "done\n" .. note .. "\n" .. picture end }
settings.alm_files_seen = 0
alm:onAlmWindow(); top().input = "sum up"
check(press(top(), "Choose file"), "file button")
check(top().title == "Ask ALM" and top().input == "sum up" and top().description == "+ plan.md\n+ p.png", "the question stays, the files are named")
press(top(), "Ask")
local content = sent.messages[#sent.messages].content
check(#sent.messages == 1 and content:find("only its beginning") and content:find("sum up$") and #content < 6500, "file text goes along, short enough for the local model")
check(not content:find("[\194-\244]\n"), "no character cut in half")
check(read(mine):find('"files":["' .. note, 1, true), "the chronicle names the files, not their content")
FilePicker.bridge.state = function() return "done" end
alm:onAlmWindow(); local n = #shown
press(top(), "Choose file"); check(#shown == n, "closing the picker changes nothing")
settings.alm_files_seen = 0
alm:onAlmWindow(); check(press(top(), "New files") and top().kind == "buttons", "new files are listed by themselves")
top().buttons[1][1].callback(); check(opened and opened:find(tmp, 1, true), "a tap opens one")
alm:onAlmWindow(); check(not press(top(), "New files (0)"), "seen files are not new again")
alm:showChronicle(); check(top().text:find("▸ capital of Italy?", 1, true) and top().text:find("✎ my note", 1, true), "chronicle window")

-- the storage itself refuses (here: a folder stands in the file's place): told once, and nothing is lost
local old = read(mine)
os.rename(mine, mine .. ".away"); os.execute("mkdir '" .. mine .. "'")
local before_fault = #shown
alm:record{ kind = "note", note = "kept one" }
check(#shown == before_fault + 1 and top().text:find("could not write its chronicle", 1, true) and top().text:find("are kept", 1, true), "the fault is told, and that the answer is kept")
alm:record{ kind = "note", note = "kept two" }
check(#shown == before_fault + 1, "but only once")
alm:showChronicle(); check(top().text:find("✎ kept two", 1, true), "the chronicle window shows what waits")
os.execute("rmdir '" .. mine .. "'"); os.rename(mine .. ".away", mine)
alm:record{ kind = "note", note = "after" }
local now_in = read(mine)
check(now_in:sub(1, #old) == old and now_in:find("kept one.*kept two.*after") and read(tmp .. "/alm.waiting.jsonl") == "", "then all of it follows the old lines, in order")

os.execute("rm -r " .. tmp)
print(string.format("alm: %d checks, %d failed", checks, failed))
os.exit(failed == 0 and 0 or 1)
