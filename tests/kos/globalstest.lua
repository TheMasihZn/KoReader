-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- A name that no one has made: a local function used above the line it stands on is nil there, and nobody hears of it before it is called.
--     luajit tests/kos/globalstest.lua
local KNOWN = { G_reader_settings = true, G_defaults = true, tensor = true, __start = true } -- tensor: what a program of the cluster is given; __start: corridorinner.lua makes it
for name in pairs(_G) do KNOWN[name] = true end
local n, wrong = 0, 0
for path in io.popen("git ls-files 'frontend/apps/kos/*.lua' 'plugins/*.lua' 'frontend/ui/*.lua'"):lines() do
    n = n + 1
    local seen = {}
    for l in io.popen("luajit -bl '" .. path .. "' 2>&1"):lines() do
        local name = l:match('GGET.*; "(.*)"')
        if name and not KNOWN[name] and not seen[name] then
            seen[name], wrong = true, wrong + 1
            print("FAIL " .. path .. ": " .. name)
        end
    end
end
print(("%d files, %d names that nobody made"):format(n, wrong))
os.exit(wrong == 0 and 0 or 1)
