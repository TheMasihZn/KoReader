--[[-- A text in a fire as a file (apps/kos/animator.lua), without UniOS. From the repository root:
    luajit tools/animator.lua <out.record> <n> <height> <text>
The boot animation: luajit tools/animator.lua <IntellijCommunityAndroid>/motion/src/main/assets/fire.record 32 5 "lim t→∞ this ☟ = ☝"
]]
package.path = "frontend/?.lua;" .. package.path
local Animator = require("apps/kos/animator")
local f = assert(io.open(arg[1], "wb"))
f:write(Animator.add("", Animator.fire(tonumber(arg[2]), tonumber(arg[3])), arg[4]))
f:close()
