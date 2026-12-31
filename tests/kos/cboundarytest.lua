-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
C is allowed only in the kernel (masih, 2026-12-22 and 23). This keeps UniOS's own Lua from calling C directly.
    luajit tests/kos/cboundarytest.lua
KOReader's own code (frontend outside apps/kos, and its plugins) is not looked at: its libraries count as kernel services.
]]
local ALLOWED = {
    ["frontend/apps/kos/qcore.lua"] = "loads the Rust kernel",
}
-- plugins that come with KOReader itself
local KOREADER = { terminal = true, SSH = true, autosuspend = true, coverbrowser = true, httpinspector = true }

local files = io.popen("git ls-files 'frontend/apps/kos/*.lua' 'plugins/*.lua'")
local n, seen = 0, {}
for path in files:lines() do
    local f = io.open(path, "rb")
    if f and not KOREADER[path:match("^plugins/([^.]+)%.koplugin") or ""] then
        n = n + 1
        local code = f:read("*a")
        local direct = code:find("ffi%.cdef") or code:find("ffi%.load") or code:find("ffi%.C%f[%W]")
        if direct then
            assert(ALLOWED[path], path .. " calls C directly; put that part into the kernel and call it by name")
            seen[path] = true
        end
    end
    if f then f:close() end
end
files:close()
for path in pairs(ALLOWED) do assert(seen[path], path .. " no longer calls C; take it off the list") end
print("C boundary ok, " .. n .. " files")
