-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The phone's one-hand mode hears where UniOS's keys begin: only a keyboard that lies at the bottom, each place once.
package.path = "frontend/?.lua;" .. package.path
package.loaded["gettext"] = setmetatable({}, { __call = function(_, t) return t end })
package.loaded["ffi/util"] = { template = function(t) return t end }
local Actions = require("apps/kos/actions")
local said = {}
local function place(y, h, visible) return { rect = { x = 0, y = y, w = 700, h = h }, visible = visible ~= false } end
Actions.keys(place(900, 700), 1600) -- off Android: nothing happens
Actions.attach(function(name, what) if name == "thumbState" then return "done=1" end said[#said + 1] = what end)
Actions.keys(place(900, 700), 1600)
Actions.keys(place(900, 700), 1600)
Actions.keys(place(200, 500), 1600) -- floating
Actions.keys(place(800, 800), 1600)
Actions.keys(place(800, 800, false), 1600)
Actions.keys({ visible = false }, 1600)
assert(table.concat(said, " ") == "keys:562 keys:0 keys:500 keys:0", table.concat(said, " "))
print("onehand ok")
