-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Run from the repository root: luajit tools/corridor/localmodel_test.lua
-- The model inside the APK: states, and what ALM does with them.
package.path = "frontend/?.lua;" .. package.path
local checks, failed = 0, 0
local function check(ok, what) checks = checks + 1; if not ok then failed = failed + 1; print("FAIL " .. what) end end

local shown, sent, switch, settings = {}, nil, true, {}
local function stub(name, value) package.loaded[name] = value end
stub("gettext", function(s) return s end)
stub("ffi/util", { template = function(t, ...)
    local a = { ... }
    return (t:gsub("%%(%d)", function(n) return tostring(a[tonumber(n)]) end))
end })
stub("dispatcher", { registerAction = function() end })
local function widget(kind) return { new = function(_self, o) o.kind = kind; return o end } end
stub("ui/widget/infomessage", widget("info"))
stub("ui/widget/inputdialog", widget("input"))
stub("ui/widget/textviewer", widget("viewer"))
stub("ui/uimanager", { show = function(_s, w) shown[#shown + 1] = w end, close = function() end,
    forceRePaint = function() end, nextTick = function(_s, f) f() end })
stub("ui/widget/container/widgetcontainer", { extend = function(_s, o)
    o.__index = o
    o.new = function(self, x) setmetatable(x, self); x:init(); return x end
    return o
end })
stub("logger", { warn = function() end })
stub("json", { encode = function(t) sent = t; return "{}" end,
    decode = function() return { choices = { { message = { content = "Rome" } } } } end })
stub("socket.http", { request = function(r) r.sink("x"); return 1, 200, {}, "OK" end })
stub("ltn12", { source = { string = function() end }, sink = { table = function(t) return function(c) t[#t + 1] = c end end } })
stub("socket", { skip = function(n, ...) return select(n + 1, ...) end })
stub("socketutil", { set_timeout = function() end, reset_timeout = function() end })
stub("device", { model = "test", isAndroid = function() return true end })
local tmp = os.tmpname(); os.remove(tmp); os.execute("mkdir -p " .. tmp)
stub("util", { makePath = function(p) os.execute("mkdir -p '" .. p .. "'") end })
stub("apps/kos/services", { enabled = function() return switch end })
settings.q_root = tmp
G_reader_settings = { readSetting = function(_s, k) return settings[k] end,
    saveSetting = function(_s, k, v) settings[k] = v end, delSetting = function(_s, k) settings[k] = nil end }

local LocalModel = require("apps/kos/localmodel")
check(LocalModel.state() == "none" and LocalModel.waitText() == nil, "desktop: no model, nothing to wait for")

local status, starts, stops = "unpacking 43", 0, 0
LocalModel._device = { status = function() return status end, start = function() starts = starts + 1 end, stop = function() stops = stops + 1 end }
check(LocalModel.waitText():find("43%%") ~= nil, "unpacking shows the percent")
status = "nospace 512"; check(LocalModel.waitText():find("512 MB") ~= nil, "missing storage")
status = "failed (1) bad file"; check(LocalModel.waitText():find("bad file") ~= nil, "failure shows its reason")

local Alm = dofile("plugins/alm.koplugin/main.lua")
local alm = Alm:new{ ui = { menu = { registerToMainMenu = function() end } } }
check(starts == 1, "ALM starts the model")

status = "starting"
alm:onAlmAsk("hello")
local w = shown[#shown]
check(sent == nil and w.title:find("^ALM #%d+$") and w.text:find("starting") and w.text:find("▸ hello"),
    "not ready: the first ALM answers and says why, nothing is sent")
check(starts == 2, "asking starts it again if Android ended it")

status = "ready"
for i = 1, 10 do alm:onAlmAsk("question " .. i) end
check(sent and sent.max_tokens == LocalModel.MAX_TOKENS, "local answers are kept short")
check(#sent.messages == 9 and sent.messages[1].role == "user" and sent.messages[9].content == "question 10",
    "local model gets the last messages, starting with a question")
check(shown[#shown].kind == "viewer" and shown[#shown].text == "Rome", "answer shown")

switch = false; alm:onKosServiceLlmChanged(); check(stops == 1, "LLM switch off stops the model")
switch = true; settings.alm_endpoint = "http://192.168.1.5:8080/v1/chat/completions"
alm:onKosServiceLlmChanged(); check(stops == 2, "another server: the model on the phone stops")
status = "none"; sent = nil
alm:onAlmAsk("x"); check(sent and sent.max_tokens == nil and #sent.messages > 9, "another server gets everything")

os.execute("rm -r " .. tmp)
print(string.format("localmodel: %d checks, %d failed", checks, failed))
os.exit(failed == 0 and 0 or 1)
