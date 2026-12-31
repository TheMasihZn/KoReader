-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests for frontend/apps/kos/pasteinstall.lua.  Run: texlua tools/corridor/pasteinstall_test.lua  (or luajit)
package.path = "frontend/?.lua;" .. package.path
local P = require("apps/kos/pasteinstall")
local lfs = require("lfs")

local failures, count = 0, 0
local function check(cond, msg)
    count = count + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

-- a reply as Claude writes it: prose, then fenced files
local reply = [[
Here is the app.

```html
<!-- unios-file: entropyDice/index.html -->
<!DOCTYPE html><title>Entropy Dice</title><p>hi</p>
```

and a plugin:

```lua
-- unios-file: notes.koplugin/main.lua
return {}
```

```lua
-- unios-file: notes.koplugin/_meta.lua
return { fullname = "Notes" }
```

```bash
echo "a normal block without a marker is ignored"
```
]]

local files, problems = P.parse(reply)
check(#files == 3, "three marked files, got " .. #files)
check(#problems == 0, "no problems")
check(files[1].path == "entropyDice/index.html", "first path")
check(files[1].content:find("<!DOCTYPE html>", 1, true) ~= nil, "html content kept")

local units = P.group(files)
check(#units == 2, "two units")
check(units[1].kind == "microapp" and units[1].name == "entropyDice", "micro-app unit")
check(units[2].kind == "plugin" and units[2].problem == nil, "plugin unit with main.lua")

-- fences lost while copying
local plain = "<!-- unios-file: a/index.html -->\n<p>A</p>\n-- unios-file: b.koplugin/main.lua\nreturn 1\n"
local f2 = P.parse(plain)
check(#f2 == 2, "unfenced: two files")
check(f2[2].content == "-- unios-file: b.koplugin/main.lua\nreturn 1\n", "unfenced: content runs to the end")

-- unsafe paths are refused
local bad, badProblems = P.parse("```\n-- unios-file: ../evil/x.lua\n```\n```\n-- unios-file: /etc/x\n```\n")
check(#bad == 0, "unsafe files refused")
check(#badProblems == 2, "two problems reported")

-- a plugin without main.lua is not installable
local noMain = P.group(P.parse("```\n-- unios-file: x.koplugin/_meta.lua\nreturn {}\n```\n"))
check(noMain[1].problem == "no main.lua", "plugin without main.lua flagged")

-- install into a temporary folder, twice (second replaces the first)
local tmp = os.tmpname(); os.remove(tmp); lfs.mkdir(tmp)
local dirs = { plugins = tmp .. "/plugins", microapps = tmp .. "/Q/microapps" }
for _, unit in ipairs(units) do
    local ok, err = P.install(unit, dirs, lfs)
    check(ok, "install " .. unit.name .. ": " .. tostring(err))
end
check(lfs.attributes(dirs.microapps .. "/entropyDice/index.html", "mode") == "file", "micro-app written")
check(lfs.attributes(dirs.plugins .. "/notes.koplugin/main.lua", "mode") == "file", "plugin written")
units[1].files[1].content = "<p>v2</p>\n"
check(P.install(units[1], dirs, lfs), "reinstall")
local h = io.open(dirs.microapps .. "/entropyDice/index.html"); local v2 = h:read("*a"); h:close()
check(v2 == "<p>v2</p>\n", "new version replaced old")
check(lfs.attributes(dirs.microapps .. "/entropyDice.old", "mode") == nil, "no leftover backup")
local apps = P.microApps(dirs.microapps, lfs)
check(#apps == 1 and apps[1] == "entropyDice", "micro-app listed")
os.execute("rm -rf '" .. tmp .. "'")

print(string.format("pasteinstall: %d checks, %d failures", count, failures))
os.exit(failures == 0 and 0 or 1)
