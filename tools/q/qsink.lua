-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Sink Q one level, from a shell, with KOReader and Q sync closed (spec: doc/qFractal.md).

  <koreader>/luajit tools/q/qsink.lua <command> <Q folder> [--lfs=<koreader>/libs/libkoreader-lfs.so]

Commands
  plan       show what a sink would do; changes nothing (start here)
  integrate  write .integral (and .integral.png when large) in every level; moves nothing
  pull       move the entries of pinned.tsv up into the top level, leaving <name>.qlink
  sink       push the whole Q one level in (Q~, move, rename), keep .q, koreader,
             pathMap.jsonl, pinned.tsv and the pinned entries on top, write .integral
  undo       undo the last sink from Q/.q/sink.log (nothing is deleted)

Run it on a copy first: cp -r /sdcard/Q /sdcard/Qcopy/Q, then use /sdcard/Qcopy/Q.
]]

local script_dir = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local repo = script_dir .. "/../.."
package.path = repo .. "/frontend/?.lua;" .. package.path

local lfs
for _, a in ipairs(arg) do
    local p = a:match("^%-%-lfs=(.+)$")
    if p then lfs = assert(package.loadlib(p, "luaopen_lfs"))() end
end
if not lfs then
    local ok, l = pcall(require, "lfs")
    if not ok then ok, l = pcall(require, "libs/libkoreader-lfs") end
    lfs = ok and l or error("lfs not found: pass --lfs=<koreader>/libs/libkoreader-lfs.so")
end

local QSink = require("apps/kos/qsink")

local fs = {}
function fs.kind(p) return lfs.attributes(p, "mode") end
function fs.size(p) return lfs.attributes(p, "size") end
function fs.mkdir(p)
    local acc = p:sub(1, 1) == "/" and "" or "."
    for seg in p:gmatch("[^/]+") do
        acc = acc .. "/" .. seg
        if not lfs.attributes(acc, "mode") then lfs.mkdir(acc) end
    end
    return lfs.attributes(p, "mode") == "directory"
end
function fs.rmdir(p) return lfs.rmdir(p) end
function fs.read(p)
    local h = io.open(p, "rb"); if not h then return nil end
    local s = h:read("*a"); h:close(); return s
end
function fs.write(p, s)
    fs.mkdir(p:match("^(.*)/[^/]*$"))
    local h = assert(io.open(p, "wb")); h:write(s); h:close(); return true
end
function fs.append(p, s)
    fs.mkdir(p:match("^(.*)/[^/]*$"))
    local h = assert(io.open(p, "ab")); h:write(s); h:close(); return true
end
function fs.list(d)
    local out = {}
    local ok, iter, obj = pcall(lfs.dir, d)
    if ok then for n in iter, obj do if n ~= "." and n ~= ".." then out[#out + 1] = n end end end
    table.sort(out)
    return out
end
function fs.rename(a, b)
    if lfs.attributes(b, "mode") then return nil, "exists: " .. b end
    return os.rename(a, b)
end

local hash
do
    local ok, sha2 = pcall(require, "ffi/sha2")
    if ok and sha2 and sha2.md5 then hash = function(s) local u = sha2.md5(); u(s); return u() end end
end

local cmd, root = arg[1], arg[2]
if not cmd or not root or cmd:match("^%-") then print((debug.getinfo(1, "S").source or ""):sub(2) .. ": see the comment at the top"); os.exit(2) end
root = root:gsub("/+$", "")
if fs.kind(root) ~= "directory" then print("no folder " .. root); os.exit(1) end
local clock = os.date("!%Y-%m-%dT%H:%MZ")

local function count(dir)
    local files, bytes = 0, 0
    for _, n in ipairs(fs.list(dir)) do
        local p = dir .. "/" .. n
        local k = fs.kind(p)
        if k == "directory" then local f, b = count(p); files, bytes = files + f, bytes + b
        elseif k == "file" then files, bytes = files + 1, bytes + (fs.size(p) or 0) end
    end
    return files, bytes
end

if cmd == "plan" then
    local temp = (root:match("^(.*)/[^/]*$") or ".") .. "/" .. QSink.TEMP
    print(("Q: %s"):format(root))
    if fs.kind(temp) then print("STOP: " .. temp .. " exists (an unfinished sink?)") end
    local levels, p = 0, root
    while fs.kind(p .. "/Q") == "directory" do levels = levels + 1; p = p .. "/Q" end
    print(("levels below the top: %d"):format(levels))
    local f, b = count(root)
    print(("files now: %d (%d bytes); all of them become level φ1"):format(f, b))
    print("kept on top (moved back up):")
    for _, n in ipairs(QSink.KEEP) do if fs.kind(root .. "/" .. n) then print("  " .. n) end end
    for _, e in ipairs(QSink.pinned(fs, root)) do print(("  %s   (pinned; link left at Q/%s.qlink)"):format(e.target, e.target)) end
    if fs.kind(root .. "/koreader") then print("KOReader is inside Q: close KOReader before sinking.") end
    print("nothing was changed.")
elseif cmd == "integrate" then
    local res = QSink.integrateAll(fs, root, clock, hash)
    for phi = 0, 64 do
        if res[phi] then print(("φ%d/.integral: %d files, %d carried, %d binary%s"):format(phi, res[phi].files,
            res[phi].carried, res[phi].binary, res[phi].png and ", .integral.png too" or "")) end
    end
elseif cmd == "pull" then
    local done = assert(QSink.pull(fs, root, "pull " .. clock, clock))
    for _, m in ipairs(done) do print(("moved %s -> %s"):format(m[1], m[2])) end
    print(#done .. " moved")
elseif cmd == "sink" then
    local rep, err = QSink.sink(fs, root, { clock = clock, version = "sink " .. clock, hash = hash })
    if not rep then print("not sunk: " .. tostring(err)); os.exit(1) end
    print(("sunk: %d moves, %d pinned pulled up, .integral %d bytes%s"):format(rep.moves, #rep.pulled, rep.bytes,
        rep.png and ", .integral.png too" or ""))
    print("undo: same command with 'undo'")
elseif cmd == "undo" then
    local n, err = QSink.undo(fs, root)
    if not n then print("not undone: " .. tostring(err)); os.exit(1) end
    print(n .. " moves undone; what the sink made is kept in " .. root .. "~undone.*")
else
    print("unknown command " .. cmd); os.exit(2)
end
