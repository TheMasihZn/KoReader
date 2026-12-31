-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests for frontend/apps/kos/actionfile.lua.  Run: texlua tools/corridor/actionfile_test.lua
package.path = "frontend/?.lua;" .. package.path
local Action = require("apps/kos/actionfile")
local failures, count = 0, 0
local function check(cond, msg) count = count + 1; if not cond then failures = failures + 1; print("FAIL: " .. msg) end end

-- "went back two Q's, typed this, waited, the output was this"
local a = Action.new{ title = "rebuild tip calculator", thread = "main", chat = "chat.2026-12-19" }
a:add{ ["do"] = "go", address = "Apps.Notes", t = 1 }
a:add{ ["do"] = "go", address = "....Apps", t = 2 }
a:add{ ["do"] = "type", text = 'say "hi"\nnext line', t = 3 }
a:add{ ["do"] = "wait", seconds = 2, t = 4 }
a:add{ ["do"] = "output", value = "done", t = 6 }
local text = a:serialize()
check(select(2, text:gsub("\n", "")) == 6, "header + five steps, one per line")
local back = Action.parse(text)
check(back.header.title == "rebuild tip calculator" and #back.steps == 5, "round trip")
check(back.steps[3].text == 'say "hi"\nnext line', "strings with quotes and newlines survive")
check(back.steps[4].seconds == 2, "numbers survive")
check(back:replayCursor({ "Q" }):where().current == "Q.Apps", "replaying the steps gives the state")

-- one thought = one file named after its command
check(Action.fileName(3, "Rebuild the tip_calculator!") == "3.rebuildTheTipCalculator.action", "camelCase, no underscores")

-- a .chat resolves into one action per command
local chat = "User: make a tip calculator\nwith 3 people\nChatGPT: here it is: tip.html\nUser: make it dark\nChatGPT: ok, dark now"
local actions = Action.fromChat(chat, "tips.chat")
check(#actions == 2, "two commands, two actions")
check(actions[1].header.title == "make a tip calculator", "title = the command's first line")
check(actions[1].steps[1].text == "make a tip calculator\nwith 3 people", "the whole command is kept")
check(actions[2].steps[2].value == "ok, dark now", "the reply is the output")

-- actions combine, merged by time
local x = Action.new{ title = "x" }; x:add{ ["do"] = "type", text = "x1", t = 1 }; x:add{ ["do"] = "type", text = "x3", t = 3 }
local y = Action.new{ title = "y" }; y:add{ ["do"] = "type", text = "y2", t = 2 }
local both = Action.combine({ x, y })
check(both.steps[1].text == "x1" and both.steps[2].text == "y2" and both.steps[3].text == "x3", "merged by time")
check(both.steps[2].fromAction == "y", "each step remembers where it came from")

-- threads like git: every branch merges back into its own origin
local th = Action.Threads.new()
th:step("main", "start")
th:branch("main", "idea", "an idea while talking")
th:step("idea", "explore")
th:branch("idea", "detail")
th:step("detail", "check one thing")
th:step("main", "go on")
local ok = pcall(th.merge, th, "idea")
check(not ok, "a branch with an open branch of its own can't merge yet")
th:merge("detail", "found it")
th:merge("idea")
check(not pcall(th.merge, th, "main"), "main merges into nothing")
local g = th:graph()
check(g:find("detail merges back into idea", 1, true) ~= nil, "graph shows the merge into the origin")
check(select(2, g:gsub("\n", "")) == 7, "one line per event")

print(string.format("actionfile: %d checks, %d failures", count, failures))
os.exit(failures == 0 and 0 or 1)
