-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every module of UniOS loads in KOReader's own LuaJIT. A pcall(require, …) hides one that does not: Arabic roots were missing for days.
local lfs = require("libs/libkoreader-lfs")
local n, failed = 0, 0
for _, dir in ipairs{ "apps/kos", "apps/kos/ui" } do
    for f in lfs.dir("frontend/" .. dir) do
        local name = f:match("^(.+)%.lua$")
        if name then
            n = n + 1
            local ok, err = pcall(require, dir .. "/" .. name)
            if not ok then failed = failed + 1 io.stderr:write("DRIVE FAIL ", tostring(err):sub(1, 300), "\n") end
        end
    end
end
io.stderr:write(("%d checks, %d failed\n"):format(n, failed))
require("ui/uimanager"):quit(failed == 0 and 0 or 1)
