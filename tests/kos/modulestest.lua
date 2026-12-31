-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- apps/kos/modules.lua: what Lua says about a start, and what the program Modules reads.  luajit tests/kos/modulestest.lua
package.path = "frontend/?.lua;" .. package.path
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
package.loaded.gettext = function(s) return s end
package.loaded.logger = { warn = function() end }

local M = require("apps/kos/modules")
check(#M.list() == 0, "no Android, no modules")

local list = M.parse("base\tbase\t82\tUniOS\t\t\nused\tmusic\t83\tMusic\t\tmusic-83|1|2\nbad\tmusic\t84\tMusic\tit is not signed by UniOS\tk\n" ..
    "missing\tide\t78\tIntelliJ\ta.bin, b.bin\tide-78\nmissing\tmodel\t78\tGemma\tb.bin\tmodel-78\nnewbase\tbase\t90\tUniOS\t/sdcard/UniOS/UniOS-base-90.apk\tk\nbroken line\n")
check(#list == 6 and list[2].title == "Music" and list[3].detail == "it is not signed by UniOS", "the lines")
local s = M.summary(list)
check(table.concat(s.missing, "|") == "a.bin|b.bin" and s.bad == 1 and s.new == 0 and s.base.version == "90", "what is to do")

check(M.failures{ ["plugins/dice.koplugin/main.lua"] = "./frontend/apps/kos/dice.lua:3: no\n\tstack: ./frontend/apps/kos/dice.lua:9: x", ["plugins/a.koplugin/main.lua"] = "module 'x' not found" }
    == "plugins/a.koplugin/main.lua\tmodule 'x' not found\nplugins/dice.koplugin/main.lua\t./frontend/apps/kos/dice.lua:3: no stack: ./frontend/apps/kos/dice.lua:9: x\n" ..
       "frontend/apps/kos/dice.lua\t./frontend/apps/kos/dice.lua:3: no stack: ./frontend/apps/kos/dice.lua:9: x", "the files that an error names")

-- a start
local later, shown, quits, said, answer
local UIManager = { quit = function() quits = quits + 1 return 7 end }
local real_quit = UIManager.quit
function UIManager:scheduleIn(_, f) later = f end
function UIManager:show(w) shown = w.text end
package.loaded["ui/uimanager"] = UIManager
package.loaded["ui/widget/infomessage"] = { new = function(_, o) return o end }
M._device = { running = function(text) said[#said + 1] = text return answer end }
local function start(bad)
    later, shown, quits, said, answer, UIManager.quit = nil, nil, 0, {}, bad, real_quit
    M.watch()
end
start(0) later()
check(#said == 1 and said[1] == "" and not shown, "all is good")
check(UIManager.quit() == 7 and quits == 1 and #said == 1, "said once")
start(1)
package.loaded.pluginloader = { failed = { ["plugins/a.koplugin/main.lua"] = "no" } }
later()
check(said[1] == "plugins/a.koplugin/main.lua\tno" and shown, "one is left out, and the user hears it")
start(0) UIManager.quit() later()
check(#said == 1 and quits == 1, "closed by the user before the time is over: a good start")
-- it runs, but nothing can be drawn
start(1) package.loaded.pluginloader = nil later()
local err = "frontend/apps/kos/scaling.lua:156: attempt to call method 'getDPI'\n\tfrontend/ui/dock.lua:270: in function"
check(not M.trouble(err) and not M.trouble(err) and #said == 1, "an error or two are none of its business")
check(M.trouble(err) and #said == 2 and said[2]:find("frontend/ui/dock.lua\t", 1, true), "the third names the files")
check(not M.trouble(err) and #said == 2, "once")
print(n .. " checks, " .. failed .. " failures")
os.exit(failed == 0 and 0 or 1)
