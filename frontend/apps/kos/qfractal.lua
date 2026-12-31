-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Q fractal: Q inside Q inside Q. Pure Lua (5.1-5.5, LuaJIT); the file system is passed in,
so the same code runs in KOReader, Termux or a test. Spec: doc/qFractal.md.

Layout (masih, 2026-12-22; replaces the 2026-12-21 layout with Q inside the KOReader folder)
  * Q sits at the root of the storage a person can reach, and KOReader sits inside Q:
        Android     /sdcard/Q            KOReader: /sdcard/Q/koreader (once moved there)
        Kindle      /mnt/us/Q            KOReader: /mnt/us/Q/koreader
        Kobo        /mnt/onboard/Q       PocketBook /mnt/ext1/Q   desktop ~/Q
    (an Android app cannot write to the real root "/", so the reachable root is /sdcard.)

Levels
  * Q is φ0: the current operating system, read-write. Q/Q is φ1, the version before it,
    Q/Q/Q is φ2, and so on: one chain, older inward. Every level below φ0 is sealed legacy.
  * Sinking (qsink.lua) pushes the whole Q one level in when it grows past a size: a new
    empty Q is made around the old one. The files the system and the models need every time
    are moved back up into φ0 (pinned.tsv), with a link left where they were.
  * A level is one step of formal entropy, φ, not a span of clock time. Clock times are only
    labels (span.tsv).

Integral
  * Every level has `.integral`: every file of every level below it, with its content, in one
    file. Reading φk/.integral = reading all of φk+1, φk+2, … so nobody has to open them.
  * When it grows large it is also written as a colour image, `.integral.png` (qpixels.lua),
    which holds the same bytes losslessly.
  * Summaries written by a model are appended to `.integral` as @summary sections.

Writing
  * Everyone can read every level. φ0 is read and write.
  * Sealed levels are append-only: .md, .tsv, .jsonl, .log, .stream, .srt can grow,
    nothing is overwritten or deleted. Generated files (level.q, .integral, links) are
    written by the sink.
]]

local QFractal = {}

QFractal.LEVEL = "Q"
QFractal.INTEGRAL = ".integral"
QFractal.INTEGRAL_PNG = ".integral.png"
QFractal.PINNED = "pinned.tsv"
QFractal.KOREADER = "koreader"
QFractal.LINK_SUFFIX = ".qlink"
QFractal.SPAN = "span.tsv"
QFractal.SEALED = ".sealed"
QFractal.META = ".q"
QFractal.LEVEL_FILE = "level.q" -- see qfile.lua

--- Files that may grow in a sealed level (append-only).
QFractal.APPENDABLE = { "%.md$", "%.tsv$", "%.jsonl$", "%.log$", "%.stream$", "%.srt$" }

local function join(a, b) return (a:sub(-1) == "/") and (a .. b) or (a .. "/" .. b) end

--[[--
Absolute KOReader folder.
env: { android = bool, data_dir = DataStorage:getDataDir(), cwd = lfs.currentdir() }
On Android data_dir is already absolute (/sdcard/koreader). Elsewhere KOReader runs from
its own folder and data_dir is ".", so the current folder is the install folder.
]]
function QFractal.koreaderDir(env)
    local d = env.data_dir or "."
    if d == "." or d == "./" then return env.cwd or "." end
    if d:sub(1, 1) ~= "/" and env.cwd then return join(env.cwd, (d:gsub("^%./", ""))) end
    return (d:gsub("/$", ""))
end

--[[--
Which Q folder to use, in this order:
  1. the folder the user chose (setting q_root)
  2. the folder KOReader sits in, when that folder is named Q (<home>/Q/koreader)
  3. <home>/Q, the root of reachable storage (the layout since 2026-12-22)
  4. <kodir>/Q if it exists (the 2026-12-21 layout, so such a device keeps working)
  5. <home>/Q (created on first run)
Returns path, reason.
]]
function QFractal.resolveRoot(fs, opts)
    if opts.setting and opts.setting ~= "" then return opts.setting, "setting" end
    local kodir = opts.kodir and opts.kodir:gsub("/$", "")
    local parent = kodir and kodir:match("^(.*)/[^/]+$")
    if parent and parent:match("/" .. QFractal.LEVEL .. "$") then return parent, "around koreader" end
    local home = opts.home and join(opts.home, QFractal.LEVEL)
    if home and fs.kind(home) == "directory" then return home, "root" end
    local inside = kodir and join(kodir, QFractal.LEVEL)
    if inside and fs.kind(inside) == "directory" then return inside, "inside koreader" end
    return home or inside, "new"
end

--[[--
The Q of this device, the same for every program: ask here, never "/sdcard/Q" by hand (a Kindle has /mnt/us/Q).
On Android the folder keeps its short name /sdcard/Q.
]]
function QFractal.here()
    local setting = G_reader_settings and G_reader_settings:readSetting("q_root")
    if type(setting) == "string" and setting ~= "" then return setting end
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    local ok_d, Device = pcall(require, "device")
    if not (ok and ok_d) then return "/sdcard/Q" end -- a test without KOReader
    local ok_a, android = pcall(require, "android")
    local storage = ok_a and type(android) == "table" and android.getExternalStoragePath and android.getExternalStoragePath() or nil
    local root = QFractal.resolveRoot({ kind = function(p) return lfs.attributes(p, "mode") end }, {
        kodir = QFractal.koreaderDir{ data_dir = require("datastorage"):getDataDir(), cwd = lfs.currentdir() },
        home = Device.home_dir or storage,
    })
    return storage and root == join(storage, QFractal.LEVEL) and "/sdcard/Q" or root
end

--- The level folder at depth φ below root (φ = 0 is root itself).
function QFractal.levelPath(root, phi)
    local p = root
    for _ = 1, phi do p = join(p, QFractal.LEVEL) end
    return p
end

--- All levels from φ0 to the active one: { { phi, path, sealed } ... }.
function QFractal.levels(fs, root)
    local out, phi, p = {}, 0, root
    while fs.kind(p) == "directory" do
        out[#out + 1] = { phi = phi, path = p, sealed = phi > 0 }
        phi = phi + 1
        p = join(p, QFractal.LEVEL)
    end
    return out
end

--- The active level: φ0, Q itself (the current operating system).
function QFractal.active(fs, root)
    return QFractal.levels(fs, root)[1] or { phi = 0, path = root, sealed = false }
end

--[[--
Hops to reach a path: how many levels a reader opens to get to it.
rel is relative to root, with "/". "notes.md" is 1 hop (φ0), "Q/Q/x" is 3 hops (φ2).
Returns hops, phi.
]]
function QFractal.hops(rel)
    local phi = 0
    for seg in rel:gmatch("[^/]+") do
        if seg == QFractal.LEVEL then phi = phi + 1 else break end
    end
    return phi + 1, phi
end

--- φ of a path relative to root (the level it belongs to).
function QFractal.phiOf(rel)
    local _, phi = QFractal.hops(rel)
    return phi
end

--[[--
Can `rel` (relative to root) be changed with `mode` ("write", "append", "delete")?
Reading is always allowed. The active level allows everything. A sealed level allows
"append" to appendable files only. Q's own metadata (.q) is never limited here.
]]
function QFractal.canChange(fs, root, rel, mode)
    if mode == "read" then return true end
    local _, phi = QFractal.hops(rel)
    local rest = rel
    for _ = 1, phi do rest = rest:gsub("^" .. QFractal.LEVEL .. "/", "", 1) end
    if rest == QFractal.META or rest:sub(1, #QFractal.META + 1) == QFractal.META .. "/" then return true end
    if rest == QFractal.LEVEL_FILE then return true end -- generated index, rewritten on refresh
    if phi == 0 then return true end
    if mode ~= "append" then return false, "sealed level φ" .. phi .. " is append-only" end
    for _, pat in ipairs(QFractal.APPENDABLE) do
        if rest:match(pat) then return true end
    end
    return false, "only text logs can grow in sealed level φ" .. phi
end

--- Appends one line to span.tsv of a level: phi \t event \t clock \t note.
function QFractal.spanLine(fs, level, phi, event, clock, note)
    fs.append(join(level, QFractal.SPAN),
        table.concat({ tostring(phi), event, clock or "", ((note or ""):gsub("[\t\n]", " ")) }, "\t") .. "\n")
end

--[[--
The integrand of a level: what an integral of everything deeper is made from, within
`budget` bytes (default 16 KB). Lists every file of the deeper levels with its size,
quotes the newest integral found deeper, then the heads of small text files.
The summary itself is written by the caller (a person or a language model) and stored with
appendIntegral. Returns text, { files, bytes, truncated }.
]]
function QFractal.integrand(fs, root, phi, budget)
    budget = budget or 16384
    local parts, used, stats = {}, 0, { files = 0, bytes = 0, truncated = false }
    local function add(s)
        if used + #s > budget then stats.truncated = true; return false end
        parts[#parts + 1] = s; used = used + #s; return true
    end
    local levels = QFractal.levels(fs, root)
    add(("# Integrand of φ%d: levels φ%d..φ%d\n\n"):format(phi, phi + 1, #levels - 1))
    local texts = {}
    for i = phi + 2, #levels do
        local lv = levels[i]
        add(("## φ%d%s\n"):format(lv.phi, lv.sealed and " (sealed)" or " (active)"))
        local function walk(dir, prefix)
            for _, name in ipairs(fs.list(dir)) do
                local p, rel = join(dir, name), prefix and (prefix .. "/" .. name) or name
                local k = fs.kind(p)
                if k == "directory" and not (prefix == nil and (name == QFractal.LEVEL or name == QFractal.META)) then
                    walk(p, rel)
                elseif k == "file" and name ~= QFractal.SEALED and name ~= QFractal.LEVEL_FILE
                    and name ~= QFractal.INTEGRAL and name ~= QFractal.INTEGRAL_PNG then
                    local size = fs.size(p) or 0
                    stats.files = stats.files + 1; stats.bytes = stats.bytes + size
                    add(("- %s (%d B)\n"):format(rel, size))
                    if rel:match("%.md$") or rel:match("%.txt$") or rel:match("%.lua$") then
                        texts[#texts + 1] = { phi = lv.phi, rel = rel, path = p, size = size }
                    end
                end
            end
        end
        walk(lv.path, nil)
        add("\n")
    end
    -- the nearest deeper integral already summarizes everything below it
    for i = phi + 2, #levels do
        local ip = join(levels[i].path, QFractal.INTEGRAL)
        if fs.kind(ip) == "file" then
            add(("## Integral already at φ%d\n\n"):format(levels[i].phi))
            add((fs.read(ip) or "") .. "\n")
            break
        end
    end
    table.sort(texts, function(a, b) return a.size < b.size end)
    for _, t in ipairs(texts) do
        if t.rel ~= QFractal.INTEGRAL then
            local body = fs.read(t.path) or ""
            if not add(("## φ%d/%s\n\n%s\n\n"):format(t.phi, t.rel, body:sub(1, 2048))) then break end
        end
    end
    return table.concat(parts), stats
end

--[[--
Appends a summary to integral.md of level φ (append-only: a new section, never an edit).
Allowed on sealed levels too.
]]
function QFractal.appendIntegral(fs, root, phi, text, clock, upto)
    local level = QFractal.levelPath(root, phi)
    local body = {}
    for line in (text:gsub("\n$", "") .. "\n"):gmatch("([^\n]*)\n") do
        body[#body + 1] = line:sub(1, 1) == "@" and ("@" .. line) or line
    end
    -- a @summary section: readIntegral (qsink.lua) skips it, models read it first
    fs.append(join(level, QFractal.INTEGRAL), ("@summary φ%d..φ%s %s\n%s\n"):format(
        phi + 1, tostring(upto or "?"), (clock or ""):gsub("%s", "_"), table.concat(body, "\n")))
end

--[[--
Lazy reading: open φ0, φ1, … one at a time and stop as soon as `enough(level, integral)`
returns true. A deeper level is never read if a shallower integral answered.
Returns level, hops (or nil, hops when nothing answered).
]]
function QFractal.resolve(fs, root, enough)
    local phi, hops = 0, 0
    while true do
        local p = QFractal.levelPath(root, phi)
        if fs.kind(p) ~= "directory" then return nil, hops end
        hops = hops + 1
        local ip = join(p, QFractal.INTEGRAL)
        local integral = fs.kind(ip) == "file" and fs.read(ip) or nil
        local lv = { phi = phi, path = p, sealed = phi > 0 }
        if enough(lv, integral) then return lv, hops end
        phi = phi + 1
    end
end

return QFractal
