-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Resolves a dotted path (doc/standards/dottedPaths.md) from the command line.
--   texlua tools/corridor/kospath.lua "<address>" [<here, dotted>] [<Q root on disk>]
--   texlua tools/corridor/kospath.lua "....Music" "Q.Apps.Notes.Drafts" /sdcard/Q
package.path = "frontend/?.lua;" .. package.path
local D = require("apps/kos/dotpath")
local address, here, qroot = arg[1], arg[2] or "Q", arg[3] or "/sdcard/Q"
if not address then print('usage: kospath.lua "<address>" [<here>] [<Q root>]'); os.exit(2) end
local hereFolders = (D.resolve(here, {}))
local folders, inside = D.resolve(address, hereFolders)
if not folders then print("error: " .. inside); os.exit(1) end
print("active directory: " .. D.format(folders))
print("selected:         " .. (#inside > 0 and D.format(folders, inside) or "-"))
print("iterated form:    " .. D.iterated(address))
print("on disk:          " .. D.toDisk(folders, qroot))
