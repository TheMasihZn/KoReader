-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- A text in a fire as a file (apps/kos/animator.lua), without UniOS. From the repository root:
    luajit tools/animator.lua <out.record> <n> <heat> <text>
The boot animation: luajit tools/animator.lua <IntellijCommunityAndroid>/motion/src/main/assets/fire.record 32 5 motto
]]
package.path = "frontend/?.lua;" .. package.path
local Animator = require("apps/kos/animator")
local f = assert(io.open(arg[1], "wb"))
f:write(Animator.add("", Animator.fire(tonumber(arg[2]), tonumber(arg[3])), arg[4]))
f:close()
