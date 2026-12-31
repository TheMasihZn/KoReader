-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Writes the colours of apps/kos/winstyle.lua into frontend/apps/kos/ui/tokens.json, for the parts of UniOS that
are not Lua (web programs, IntelliJ). Run it from the repository root after changing a colour:

    luajit tools/uiTokens.lua

tools/corridor/uiparts_test.lua fails when the two differ.
]]
package.path = "frontend/?.lua;" .. package.path
local Style = require("apps/kos/winstyle")

local function text()
    local themes = {}
    for _, theme in ipairs{ "light", "dark" } do
        local names, lines = {}, {}
        for name in pairs(Style.palette(theme == "dark")) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            lines[#lines + 1] = ('    "%s": "#%02x%02x%02x"'):format(name, unpack(Style.palette(theme == "dark")[name]))
        end
        themes[#themes + 1] = ('  "%s": {\n%s\n  }'):format(theme, table.concat(lines, ",\n"))
    end
    return "{\n" .. table.concat(themes, ",\n") .. "\n}\n"
end

if ... == "text" then return text() end
local f = assert(io.open("frontend/apps/kos/ui/tokens.json", "w"))
f:write(text())
f:close()
