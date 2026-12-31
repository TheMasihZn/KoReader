-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The fonts of UniOS in the user's own hand, made on a computer, for what can't make them itself (Android's screens, web pages).

    luajit tools/handLetters.lua <letters.jsonl> <folder>      from the folder of the repository
]]
package.path = "frontend/?.lua;" .. package.path
local HandLetters = require("apps/kos/handletters")
local L = HandLetters.new(assert(arg[1]))
for style, pen in pairs(HandLetters.PENS) do
    local f = assert(io.open("resources/icons/UniOSHand-" .. style .. ".ttf", "rb"))
    local font = HandLetters.fontOf(f:read("*a"), L.letters, pen)
    f:close()
    if not font then error("no letter is in the font") end
    f = assert(io.open(arg[2] .. "/UniOSHand-" .. style .. ".ttf", "wb"))
    f:write(font)
    f:close()
    print(style, #font, L:count() .. " letters")
end
