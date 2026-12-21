--[[--
Q fractal: Q inside Q inside Q. Pure Lua (5.1-5.5, LuaJIT); the file system is passed in,
so the same code runs in KOReader, Termux or a test. Spec: doc/qFractal.md.

Where Q lives
  * Q sits inside the KOReader folder of every device, wherever KOReader is installed:
        Kindle      /mnt/us/koreader/Q
        Kobo        /mnt/onboard/.adds/koreader/Q
        PocketBook  /mnt/ext1/applications/koreader/Q
        Android     /sdcard/koreader/Q   (the app's data folder; the APK itself is not reachable)
        desktop     ~/.config/koreader/Q, or the folder KOReader runs from
  * The user's own folders sit at the root of accessible storage (Device.home_dir:
    /mnt/us, /mnt/onboard, /mnt/ext1, /sdcard, /home/root, $HOME).

Levels
  * <kodir>/Q is level φ0. Its inner folder Q/Q is φ1, Q/Q/Q is φ2, and so on: a chain.
  * The deepest level is the active desktop. Every other level is sealed: legacy code.
  * "Going one level in" (descend) seals the active level and opens a new, empty inner Q.
    Nothing is moved or copied, so an update never rewrites old files on any device.
  * A level is one step of formal entropy, φ, not a span of clock time. The clock time of
    each step is kept only as a label (span.tsv), never as the order.

Integrals
  * Every level has integral.md: a summary of everything deeper than itself.
  * Integrals are append-only: a new integral is a new section at the end, never an edit.
  * A reader starts at φ0 and goes one level in only when the integral it has does not
    answer the question (resolve). Hops = levels read.

Writing
  * Everyone can read every level.
  * The active level is read and write.
  * Sealed levels are append-only: integral.md, span.tsv and *.jsonl/*.log/*.stream files
    can grow, nothing can be overwritten or deleted.
]]

local QFractal = {}

QFractal.LEVEL = "Q"
QFractal.INTEGRAL = "integral.md"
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
  2. <kodir>/Q if it exists (the new place)
  3. <home>/Q if it exists (the old place, so a device that already has Q keeps working)
  4. <kodir>/Q (created on first run)
Returns path, reason.
]]
function QFractal.resolveRoot(fs, opts)
    if opts.setting and opts.setting ~= "" then return opts.setting, "setting" end
    local new = join(opts.kodir, QFractal.LEVEL)
    if fs.kind(new) == "directory" then return new, "koreader" end
    if opts.home then
        local old = join(opts.home, QFractal.LEVEL)
        if fs.kind(old) == "directory" then return old, "legacy" end
    end
    return new, "new"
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
        out[#out + 1] = { phi = phi, path = p, sealed = fs.kind(join(p, QFractal.SEALED)) == "file" }
        phi = phi + 1
        p = join(p, QFractal.LEVEL)
    end
    return out
end

--- The active level (the deepest one).
function QFractal.active(fs, root)
    local l = QFractal.levels(fs, root)
    return l[#l]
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
    local level = QFractal.levelPath(root, phi)
    local sealed = fs.kind(join(level, QFractal.SEALED)) == "file"
    if not sealed then return true end
    if mode ~= "append" then return false, "sealed level φ" .. phi .. " is append-only" end
    for _, pat in ipairs(QFractal.APPENDABLE) do
        if rest:match(pat) then return true end
    end
    return false, "only text logs can grow in sealed level φ" .. phi
end

--- Appends one line to span.tsv of a level: phi \t event \t clock \t note.
local function spanLine(fs, level, phi, event, clock, note)
    fs.append(join(level, QFractal.SPAN),
        table.concat({ tostring(phi), event, clock or "", ((note or ""):gsub("[\t\n]", " ")) }, "\t") .. "\n")
end

--[[--
Go one level in: seal the active level and open a new inner Q. Nothing is moved.
clock: a label such as an ISO date (only a label: φ is the order). Returns the new level.
]]
function QFractal.descend(fs, root, clock, note)
    if fs.kind(root) ~= "directory" then fs.mkdir(root) end
    local act = QFractal.active(fs, root)
    if fs.kind(join(act.path, QFractal.SPAN)) ~= "file" then
        spanLine(fs, act.path, act.phi, "open", clock, "first level")
    end
    spanLine(fs, act.path, act.phi, "seal", clock, note)
    fs.append(join(act.path, QFractal.SEALED), (clock or "") .. "\n")
    local inner = join(act.path, QFractal.LEVEL)
    fs.mkdir(inner)
    spanLine(fs, inner, act.phi + 1, "open", clock, note)
    return { phi = act.phi + 1, path = inner, sealed = false }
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
                elseif k == "file" and name ~= QFractal.SEALED and name ~= QFractal.LEVEL_FILE then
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
    fs.append(join(level, QFractal.INTEGRAL),
        ("\n## ∫ φ%d..φ%s · %s\n\n%s\n"):format(phi + 1, tostring(upto or "?"), clock or "", text))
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
        local lv = { phi = phi, path = p, sealed = fs.kind(join(p, QFractal.SEALED)) == "file" }
        if enough(lv, integral) then return lv, hops end
        phi = phi + 1
    end
end

return QFractal
