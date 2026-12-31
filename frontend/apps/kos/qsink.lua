-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Q sink: push the whole Q one level into the fractal, keep what is needed on top, and write
the integral that makes the lower levels unnecessary to read. Pure Lua (5.1-5.5, LuaJIT);
the file system is passed in. Spec: doc/qFractal.md. Run it with KOReader and sync closed.

Sinking (masih, 2026-12-23), for <parent>/Q:
  1. make <parent>/Q~            (two folders named Q cannot sit side by side)
  2. move <parent>/Q  -> <parent>/Q~/Q
  3. rename <parent>/Q~ -> <parent>/Q
  Now the old operating system is Q/Q (φ1) and Q (φ0) is new and nearly empty.
  4. Kept on top: .q (Q's own metadata), koreader (KOReader's folder), pathMap.jsonl,
     pinned.tsv, and every entry of pinned.tsv. Each is MOVED up from Q/Q, never copied
     (no copies); a pinned file leaves a link, <name>.qlink, holding its new dotted address.
     Every move is appended to Q/pathMap.jsonl (DotPath's reference table), so old
     addresses still resolve.
  5. Q/.integral: every file of Q/Q with its content, then everything Q/Q/.integral held,
     re-addressed. Reading it = reading all lower levels. Also written as Q/.integral.png.
  6. Q/span.tsv, Q/.q/sink.log (every rename, for undo), Q/.q/shift.jsonl (when the master
     sinks).

pinned.tsv, one line per entry:  target \t source \t note
  target: path in φ0 (e.g. "functions" or "docs/CHECKLIST.md")
  source: where it is now, relative to φ0 (empty = "Q/" .. target, the level just sunk)
Pulling (QSink.pull) moves every entry whose source exists and whose target does not.
]]

local QSink = {}

QSink.TEMP = "Q~"
QSink.KEEP = { ".q", "koreader", "pathMap.jsonl", "pinned.tsv" }
QSink.LOG = ".q/sink.log"
QSink.PNG_OVER = 1024 * 1024 -- also write .integral.png when .integral is bigger (0 = always)

local INTEGRAL, INTEGRAL_PNG, LINK = ".integral", ".integral.png", ".qlink"

local function join(a, b) return (a:sub(-1) == "/") and (a .. b) or (a .. "/" .. b) end
local function dirname(p) return p:match("^(.*)/[^/]*$") or "." end
local function basename(p) return p:match("([^/]+)/*$") end

local function jsonStr(s)
    return '"' .. tostring(s):gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
        return ("\\u%04x"):format(c:byte())
    end) .. '"'
end

--- "a/b c.md" -> dotted address "Q.a.b c.md" (Q prefixes per level: "Q/a" -> "Q.Q.a").
function QSink.address(rel)
    return "Q." .. rel:gsub("/", ".")
end

--- Reads pinned.tsv -> { { target, source, note } }.
function QSink.pinned(fs, root)
    local out = {}
    local s = fs.read(join(root, "pinned.tsv")) or ""
    for line in s:gmatch("[^\n]+") do
        if not line:match("^%s*#") then
            local target, source, note = line:match("^([^\t]*)\t?([^\t]*)\t?(.*)$")
            target = target and target:gsub("^%s+", ""):gsub("%s+$", "")
            if target and target ~= "" and target ~= "target" then
                out[#out + 1] = { target = target, source = (source ~= "" and source) or ("Q/" .. target), note = note }
            end
        end
    end
    return out
end

local function moveLogged(fs, log, from, to)
    local ok, err = fs.rename(from, to)
    if not ok then return nil, err or ("cannot move " .. from) end
    log[#log + 1] = { from, to }
    return true
end

--- Moves pinned entries up into φ0, leaving links. Returns list of { from, to } done.
function QSink.pull(fs, root, version, clock, log)
    log = log or {}
    local done = {}
    for _, e in ipairs(QSink.pinned(fs, root)) do
        local src, dst = join(root, e.source), join(root, e.target)
        if fs.kind(src) and not fs.kind(dst) then
            fs.mkdir(dirname(dst))
            local ok, err = moveLogged(fs, log, src, dst)
            if not ok then return nil, err end
            fs.write(src .. LINK, QSink.address(e.target) .. "\n")
            fs.append(join(root, "pathMap.jsonl"), ('{"version":%s,"from":%s,"to":%s,"t":%s}\n'):format(
                jsonStr(version or ""), jsonStr(QSink.address(e.source)), jsonStr(QSink.address(e.target)), jsonStr(clock or "")))
            done[#done + 1] = { e.source, e.target }
        end
    end
    return done, log
end

local function isBinary(s) return s:find("\0", 1, true) ~= nil end

local function escapeBody(body)
    local out = {}
    for line in (body .. (body:sub(-1) == "\n" and "" or "\n")):gmatch("([^\n]*)\n") do
        out[#out + 1] = line:sub(1, 1) == "@" and ("@" .. line) or line
    end
    return table.concat(out, "\n")
end

--[[--
Writes the integral of φ0 from the level below (Q/Q) and that level's own integral.
Sections: "@file <path>" (text, exact bytes; a file without a final newline gets
"@end nonl"), "@binary <path>" (size and md5, the bytes stay in that level), and every
section of the lower integral with its paths moved one level in. Returns text, stats.
]]
function QSink.integral(fs, root, clock, hash)
    local below = join(root, "Q")
    local parts, stats = {}, { files = 0, binary = 0, bytes = 0, carried = 0 }
    local function walk(dir, rel)
        for _, name in ipairs(fs.list(dir)) do
            local p, r = join(dir, name), rel and (rel .. "/" .. name) or name
            local top = rel == nil
            local skip = (top and (name == "Q" or name == INTEGRAL or name == INTEGRAL_PNG or name == "level.q"
                or name == ".sealed")) or name:sub(-#LINK) == LINK
            if not skip then
                local k = fs.kind(p)
                if k == "directory" then walk(p, r)
                elseif k == "file" then
                    local data = fs.read(p) or ""
                    stats.files = stats.files + 1; stats.bytes = stats.bytes + #data
                    if isBinary(data) then
                        stats.binary = stats.binary + 1
                        parts[#parts + 1] = "@binary Q/" .. r
                        parts[#parts + 1] = ("size=%d\tmd5=%s"):format(#data, hash and hash(data) or "")
                    else
                        parts[#parts + 1] = "@file Q/" .. r
                        if data ~= "" then parts[#parts + 1] = escapeBody(data:gsub("\n$", "")) end
                        if data ~= "" and data:sub(-1) ~= "\n" then parts[#parts + 1] = "@end nonl" end
                    end
                end
            end
        end
    end
    walk(below, nil)
    -- carry the lower integral, one level further in (made first when it is missing)
    if fs.kind(join(below, "Q")) == "directory" and not fs.kind(join(below, INTEGRAL)) then
        QSink.writeIntegral(fs, below, clock, hash)
    end
    local lower = fs.read(join(below, INTEGRAL))
    if lower then
        for line in (lower:gsub("\n$", "") .. "\n"):gmatch("([^\n]*)\n") do
            if line:match("^#!q ") then -- header of the lower integral: dropped
            elseif line:match("^@file ") or line:match("^@binary ") then
                local t, path = line:match("^@(%S+) (.*)$")
                parts[#parts + 1] = "@" .. t .. " Q/" .. path
                stats.carried = stats.carried + 1
            else parts[#parts + 1] = line end
        end
    end
    local head = ("#!q 1 ∫Q clock=%s files=%d phi=0"):format((clock or ""):gsub("%s", "_"), stats.files + stats.carried)
    return head .. "\n" .. table.concat(parts, "\n") .. "\n", stats
end

--- Writes <level>/.integral (and .integral.png when large). Returns stats, bytes.
function QSink.writeIntegral(fs, level, clock, hash, png_over)
    local text, stats = QSink.integral(fs, level, clock, hash)
    fs.write(join(level, INTEGRAL), text)
    png_over = png_over or QSink.PNG_OVER
    stats.png = png_over == 0 or #text > png_over
    if stats.png then fs.write(join(level, INTEGRAL_PNG), require("apps/kos/qpixels").encode(text)) end
    return stats, #text
end

--[[--
Integrates every level that has a level below it, deepest first, without moving anything.
For a Q that was sunk by hand: afterwards φ0/.integral holds every file of every lower level.
Returns { [phi] = stats }.
]]
function QSink.integrateAll(fs, root, clock, hash, png_over)
    local chain, p = {}, root
    while fs.kind(join(p, "Q")) == "directory" do chain[#chain + 1] = p; p = join(p, "Q") end
    local out = {}
    for i = #chain, 1, -1 do
        local stats = QSink.writeIntegral(fs, chain[i], clock, hash, png_over)
        out[i - 1] = stats
    end
    return out
end

--[[--
Reads an integral back into { [path] = content } (text files) and { [path] = "size=…" }
(binary entries). Used to check that nothing was lost, and by models that want one file.
]]
function QSink.readIntegral(text)
    local files, binary = {}, {}
    local cur, kind, lines = nil, nil, nil
    local function flush()
        if cur then
            local body = table.concat(lines, "\n")
            if kind == "file" then files[cur] = #lines > 0 and (body .. "\n") or "" else binary[cur] = body end
        end
    end
    for line in (text .. (text:sub(-1) == "\n" and "" or "\n")):gmatch("([^\n]*)\n") do
        if line:sub(1, 2) == "@@" then
            if lines then lines[#lines + 1] = line:sub(2) end
        elseif line == "@end nonl" then
            if cur and kind == "file" then flush(); files[cur] = files[cur]:sub(1, -2); cur = nil end
        elseif line:sub(1, 1) == "@" then
            flush()
            local t, name = line:match("^@(%S+)%s*(.*)$")
            if t == "file" or t == "binary" then cur, kind, lines = name, t, {} else cur, lines = nil, nil end
        elseif lines then
            lines[#lines + 1] = line
        end
    end
    flush()
    return files, binary
end

--[[--
Sinks <parent>/Q one level. opts: { clock, version, hash, instance, png_over, master_ok }.
Refuses when <parent>/Q~ exists. Returns a report, or nil, reason. On a failure in the
renames it undoes what it did.
]]
function QSink.sink(fs, root, opts)
    opts = opts or {}
    local parent = dirname(root)
    local temp = join(parent, QSink.TEMP)
    if fs.kind(root) ~= "directory" then return nil, "no Q at " .. root end
    if fs.kind(temp) then return nil, temp .. " already exists: finish or undo the last sink first" end
    local log = {}
    local function fail(err)
        for i = #log, 1, -1 do fs.rename(log[i][2], log[i][1]) end
        if fs.kind(temp) == "directory" and #fs.list(temp) == 0 then fs.rmdir(temp) end
        return nil, err
    end
    if not fs.mkdir(temp) then return nil, "cannot make " .. temp end
    local ok, err = moveLogged(fs, log, root, join(temp, "Q"))
    if not ok then return fail(err) end
    ok, err = moveLogged(fs, log, temp, root)
    if not ok then return fail(err) end
    -- what always stays on top
    for _, name in ipairs(QSink.KEEP) do
        local src = join(join(root, "Q"), name)
        if fs.kind(src) then
            ok, err = moveLogged(fs, log, src, join(root, name))
            if not ok then return fail(err) end
        end
    end
    local version = opts.version or ("sink " .. (opts.clock or ""))
    fs.append(join(root, "pathMap.jsonl"), ('{"version":%s,"from":"Q","to":"Q.Q","t":%s}\n'):format(
        jsonStr(version), jsonStr(opts.clock or "")))
    local pulled
    pulled, err = QSink.pull(fs, root, version, opts.clock, log)
    if not pulled then return fail(err) end
    -- the integral of everything below
    local stats, bytes = QSink.writeIntegral(fs, root, opts.clock, opts.hash, opts.png_over)
    fs.write(join(join(root, "Q"), ".sealed"), (opts.clock or "") .. "\n")
    fs.append(join(root, "span.tsv"), ("0\tsink\t%s\t%s\n"):format(opts.clock or "", version:gsub("[\t\n]", " ")))
    fs.mkdir(join(root, ".q"))
    local lines = { ("# sink %s %s"):format(opts.clock or "", version) }
    for _, m in ipairs(log) do lines[#lines + 1] = m[1] .. "\t" .. m[2] end
    fs.append(join(root, QSink.LOG), table.concat(lines, "\n") .. "\n")
    return { moves = #log, pulled = pulled, integral = stats, png = stats.png, bytes = bytes }
end

--[[--
Undoes the last sink of <parent>/Q from Q/.q/sink.log: every rename in reverse. Nothing is
deleted: what the sink generated in the new top level (.integral, span.tsv, …) ends up in
<parent>/Q~undone.<n>/top, and the links left by pinned moves in <parent>/Q~undone.<n>/links.
Returns the number of renames undone, or nil, reason.
]]
function QSink.undo(fs, root)
    local log = fs.read(join(root, QSink.LOG))
    if not log then return nil, "no sink.log" end
    local blocks, cur = {}, nil
    for line in log:gmatch("[^\n]+") do
        if line:match("^# sink") then cur = { moves = {} }; blocks[#blocks + 1] = cur
        elseif line:match("^# undone") then
            for i = #blocks, 1, -1 do if not blocks[i].undone then blocks[i].undone = true; break end end
        elseif cur then
            local a, b = line:match("^([^\t]+)\t([^\t]+)$")
            if a then cur.moves[#cur.moves + 1] = { a, b } end
        end
    end
    local last
    for i = #blocks, 1, -1 do if not blocks[i].undone then last = blocks[i]; break end end
    if not last or #last.moves == 0 then return nil, "nothing to undo" end
    local temp = join(dirname(root), QSink.TEMP)
    local n = 1
    while fs.kind(temp .. "undone." .. n) do n = n + 1 end
    local aside = temp .. "undone." .. n
    fs.mkdir(join(aside, "links"))
    fs.append(join(root, QSink.LOG), "# undone\n")
    -- the seal the sink put on the level below goes aside too, so that level is the top again as it was
    if fs.kind(join(join(root, "Q"), ".sealed")) then fs.rename(join(join(root, "Q"), ".sealed"), join(aside, "sealed")) end
    for i = #last.moves, 1, -1 do
        local from, to = last.moves[i][1], last.moves[i][2]
        if fs.kind(from .. LINK) then
            fs.rename(from .. LINK, join(join(aside, "links"), i .. "." .. basename(from) .. LINK))
        end
        local ok, err = fs.rename(to, from)
        if not ok then return nil, ("undo stopped at %s -> %s: %s"):format(to, from, tostring(err)) end
    end
    if fs.kind(temp) then fs.rename(temp, join(aside, "top")) end
    return #last.moves
end

return QSink
