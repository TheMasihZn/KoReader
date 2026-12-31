-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Choosing a file (apps/kos/choosefile.lua), the parts without a screen. Run by tools/corridor/test.lua, or alone:
--     luajit tools/corridor/choosefile_test.lua
package.path = "frontend/?.lua;" .. package.path
local C = require("apps/kos/choosefile")

local function run(check)
    local r = C.request{ mode = "nonsense", extensions = { ".Java", "*.kt", "", 5, "*" }, title = 3, multiple = true }
    check(r.mode == "any" and r.title == nil and r.multiple and table.concat(r.extensions, " ") == "java kt", "a request is cleaned")
    check(not C.request{ mode = "save", multiple = true }.multiple, "one name to save under")
    check(C.request("x").mode == "any" and C.request{ extensions = {} }.extensions == nil, "nothing asked: anything goes")
    check(C.decode("%2Fa%20b%2F%D9%86.txt") == "/a b/ن.txt", "percent-encoded paths")
    local open, any = C.request{ mode = "open" }, C.request{}
    check(C.result(open, "/a", {}) == nil and C.result(any, "/a", {})[1] == "/a", "an empty choice is the folder, where folders count")
    local picked = { "/a/x" }
    check(C.result(open, "/a", picked) ~= picked, "the answer is a copy")
end

if arg and arg[0] and arg[0]:find("choosefile_test", 1, true) then
    local bad, n = 0, 0
    run(function(ok, msg) n = n + 1; if not ok then bad = bad + 1; print("FAIL: " .. msg) end end)
    print(("%d checks, %d failed"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
return run
