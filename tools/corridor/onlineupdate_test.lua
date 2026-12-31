-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- An online package that this build already contains is not offered as new.
--     luajit tools/corridor/onlineupdate_test.lua      (from the repository root)
package.path = "frontend/?.lua;" .. package.path
package.preload["datastorage"] = function() return {} end
package.preload["libs/libkoreader-lfs"] = function() return {} end
package.preload["logger"] = function() return {} end
local installed = {}
G_reader_settings = { readSetting = function() return installed end } -- luacheck: ignore

local U = require("apps/kos/onlineupdate")
local checks, failures = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

package.loaded["apps/kos/buildcommits"] = nil
check(U.isNew{ id = "256f96fe" }, "without a commit list every other package is new")
package.loaded["apps/kos/buildcommits"] = { ["256f96fe"] = true }
check(not U.isNew{ id = "256f96fe" }, "contained commit, 8 digits")
check(not U.isNew{ id = "256f96feab" }, "contained commit, longer id")
check(U.isNew{ id = "deadbeef1" }, "unknown commit is new")
installed = { id = "deadbeef1" }
check(not U.isNew{ id = "deadbeef1" }, "already installed is not new")

print(("onlineupdate: %d checks, %d failures"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
