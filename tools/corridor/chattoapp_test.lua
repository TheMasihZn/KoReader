-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests for frontend/apps/kos/chattoapp.lua.  Run: texlua tools/corridor/chattoapp_test.lua
package.path = "frontend/?.lua;" .. package.path
local C = require("apps/kos/chattoapp")
local P = require("apps/kos/pasteinstall")
local lfs = require("lfs")

local failures, count = 0, 0
local function check(cond, msg)
    count = count + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

-- a Q folder with one registered function and one micro-app
local q = os.tmpname(); os.remove(q); lfs.mkdir(q)
lfs.mkdir(q .. "/functions"); lfs.mkdir(q .. "/microapps"); lfs.mkdir(q .. "/microapps/entropyDice")
local f = io.open(q .. "/functions/vibrate.lua", "wb"); f:write("-- vibrate(level): vibrates the phone, level −2…2\nreturn {}\n"); f:close()
f = io.open(q .. "/microapps/entropyDice/index.html", "wb"); f:write("<p>x</p>"); f:close()

local context = C.osContext(q, lfs)
check(context:find("vibrate.lua: vibrate(level)", 1, true) ~= nil, "registered function listed with its first line")
check(context:find("entropyDice", 1, true) ~= nil, "existing micro-app listed")

local chat = "User: make me a tip calculator\nChatGPT: here is tip.html ..."
local messages = C.buildMessages(chat, "make it work offline", context)
check(#messages == 2 and messages[1].role == "system" and messages[2].role == "user", "system then user")
check(messages[1].content:find("unios-file:", 1, true) ~= nil, "standards demand the marker")
check(messages[1].content:find("vibrate.lua", 1, true) ~= nil, "OS context is read first, inside the system message")
check(messages[2].content:find("<chat>\n" .. chat, 1, true) ~= nil, "chat included as reference")
check(messages[2].content:find("What I want: make it work offline", 1, true) ~= nil, "request included")
check(C.buildMessages(chat, "", "")[2].content:find("Rebuild the program", 1, true) ~= nil, "default request")
check(C.asOnePrompt(messages):find("<chat>", 1, true) ~= nil, "one prompt for pasting elsewhere")

-- what a model following the standards replies is installable as it is
local reply = "```html\n<!-- unios-file: tipCalculator/index.html -->\n<!DOCTYPE html><title>Tip</title>\n```\nDone."
local units = P.group((P.parse(reply)))
check(#units == 1 and units[1].kind == "microapp" and units[1].name == "tipCalculator", "reply installs as a micro-app")

os.execute("rm -rf '" .. q .. "'")
print(string.format("chattoapp: %d checks, %d failures", count, failures))
os.exit(failures == 0 and 0 or 1)
