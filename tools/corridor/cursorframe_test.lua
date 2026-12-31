-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests for frontend/apps/kos/cursorframe.lua.  Run: texlua tools/corridor/cursorframe_test.lua
package.path = "frontend/?.lua;" .. package.path
local CursorFrame = require("apps/kos/cursorframe")
local Action = require("apps/kos/actionfile")
local DotPath = require("apps/kos/dotpath")
local failures, count = 0, 0
local function check(cond, msg) count = count + 1; if not cond then failures = failures + 1; print("FAIL: " .. msg) end end
local path = os.tmpname()
os.remove(path)
local t = 0
local frame = CursorFrame.new{ actionFile = path, clock = function() t = t + 1; return t end, title = "test session" }
frame:go("Apps.Notes"); frame:go("....Music"); local stop = frame:stop()
local f = io.open(path, "rb"); local text = f:read("*a"); f:close(); os.remove(path)
local a = Action.parse(text)
check(a.header.title == "test session", "header written once")
check(#a.steps == 3, "every move and the stop are steps")
check(a.steps[3]["do"] == "stop" and a.steps[3].trail == "Apps.Notes....Music", "the stop carries the whole trail")
check(DotPath.replay(stop.trail, { "Q" }):where().current == frame:where().current, "reproducible")
check(a:replayCursor({ "Q" }):where().current == "Q.Music", "replaying the .action gives the same place")
print(string.format("cursorframe: %d checks, %d failures", count, failures))
os.exit(failures == 0 and 0 or 1)
