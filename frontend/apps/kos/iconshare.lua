-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
One set of own icons for all UniOS devices of a person, with the same address everywhere (functions/sharedIcons.function).

masih, 2026-12-26: "the characters we need as one package, one font, centralized and shared, as a literature that all nodes of
the Unified Operating System of a person have in common."

Built as the settings are (apps/kos/qsettings.lua): Q reaches every device, so what is in it reaches them too.
    Q/.q/icons/<instance>.icons     what this device did, one line each, only ever added to; only this device writes it:
                                        <time>\t<name>\t<drawing or ->\t<U+address>\t<own|program>
    Q/.q/icons/svg/<drawing>.svg    a drawing, named after its content; never changed, so nothing is lost by a newer one
    <data folder>/icons/shared.tsv  what this device has taken over or told: <name>\t<drawing or ->
Rules, the same on every device, so all come to the same result without asking each other:
    drawing   the newest line of a name wins; "-" is: back to the standard icon
    address   the oldest line of a name gives it. Two names that got the same address on two devices before they met: the
              older one keeps it, the other goes to the next free one
A new address is made from the name, so the same icon gets the same one also on devices that never met.
own: replaces an icon, put where the user's icons are. program: a program that this device may not have; only for the font.
]]

local IconShare = {}

IconShare.FIRST, IconShare.LAST = 0x102000, 0x10EFFF -- 53,248 addresses

---------------------------------------------------------------- pure

--- The address for a new name: from its letters, or the next one that is free. taken: set of addresses.
function IconShare.claim(name, taken)
    local n, h = IconShare.LAST - IconShare.FIRST + 1, 5381
    for i = 1, #name do h = (h * 33 + name:byte(i)) % 4294967296 end
    for k = 0, n - 1 do
        local code = IconShare.FIRST + (h + k) % n
        if not taken[code] then return code end
    end
end

function IconShare.line(e) return ("%d\t%s\t%s\tU+%X\t%s"):format(e.t, e.name, e.svg, e.code, e.kind) end

--- texts: { [instance] = journal }. Returns { [name] = { svg, t, by, kind, code } }: what all devices agree on.
function IconShare.merge(texts)
    local events = {}
    for by, text in pairs(texts) do
        local n = 0
        for line in text:gmatch("[^\n]+") do
            local t, name, svg, code, kind = line:match("^(%d+)\t([%w%._%-]+)\t([%w%-]+)\tU%+(%x+)\t(%a+)$")
            if t then n = n + 1 events[#events + 1] = { t = tonumber(t), n = n, by = by, name = name, svg = svg, code = tonumber(code, 16), kind = kind } end
        end
    end
    table.sort(events, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        if a.by ~= b.by then return a.by < b.by end
        return a.n < b.n
    end)
    local out, wanted, order = {}, {}, {}
    for _, e in ipairs(events) do
        local o = out[e.name]
        if not o then
            o = { code = e.code }
            out[e.name], order[#order + 1] = o, e.name
            wanted[e.code] = true
        end
        o.svg, o.t, o.by, o.kind = e.svg, e.t, e.by, e.kind
    end
    local given = {}
    for _, name in ipairs(order) do
        local o = out[name]
        if given[o.code] then
            local code = o.code
            repeat code = code < IconShare.LAST and code >= IconShare.FIRST and code + 1 or IconShare.FIRST until not given[code] and not wanted[code]
            o.code = code
        end
        given[o.code] = true
    end
    return out
end

--- What is to be done. here: { [name] = { svg, t, kind } } icons on this device now; had: { [name] = svg } what was taken over or
-- told; shared: merge(). Returns tell = names to write into the journal, take = names whose drawing is taken from Q.
function IconShare.plan(here, had, shared)
    local tell, take, names = {}, {}, {}
    for _, t in ipairs{ here, had, shared } do for name in pairs(t) do names[name] = true end end
    for name in pairs(names) do
        local mine, theirs = here[name] and here[name].svg or "-", shared[name]
        local changed = mine ~= (had[name] or "-")
        if here[name] and here[name].kind == "program" then
            if not theirs or theirs.svg == "-" then tell[#tell + 1] = name end
        elseif theirs and theirs.kind == "program" then
            if mine ~= "-" then tell[#tell + 1] = name end -- the user's own instead of the program's
        elseif not theirs then
            if mine ~= "-" then tell[#tell + 1] = name end
        elseif mine ~= theirs.svg then
            -- both sides changed: the newer one; an icon taken away has no time of its own and counts as now
            if changed and (not here[name] or here[name].t >= theirs.t) then tell[#tell + 1] = name else take[#take + 1] = name end
        end
    end
    table.sort(tell) table.sort(take)
    return tell, take
end

---------------------------------------------------------------- on the device

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return text
end

local function write(path, text)
    local f = io.open(path .. ".tmp", "wb")
    if not f then return false end
    f:write(text)
    f:close()
    return os.rename(path .. ".tmp", path)
end

local function folder()
    if not G_reader_settings or G_reader_settings:isFalse("kos_icons_share") then return nil end
    local lfs = require("libs/libkoreader-lfs")
    local root, me = require("apps/kos/qfractal").here(), G_reader_settings:readSetting("q_instance_id")
    if not me or lfs.attributes(root, "mode") ~= "directory" then return nil end -- no Q here: the icons stay on this device
    return root .. "/.q/icons", me
end

--- The shared table: name -> { svg, code, kind, … }, and the folder; empty without a Q.
function IconShare.read()
    local dir = folder()
    local texts, lfs = {}, require("libs/libkoreader-lfs")
    if dir and lfs.attributes(dir, "mode") == "directory" then
        for f in lfs.dir(dir) do
            local by = f:match("^(.+)%.icons$")
            if by then texts[by] = read(dir .. "/" .. f) or "" end
        end
    end
    return IconShare.merge(texts), dir
end

--- The file of a shared program icon that this device does not have the program for.
function IconShare.file(entry, dir) return ("%s/svg/%s.svg"):format(dir, entry.svg) end

--- Tells the others and takes over from them. icons_dir: the user's icons. programs: { { name, file }, … }. code(name): its address
-- if it has one. Returns whether something was taken over.
function IconShare.sync(icons_dir, programs, code)
    local dir, me = folder()
    if not dir then return false end
    local lfs, md5 = require("libs/libkoreader-lfs"), require("ffi/sha2").md5
    local root = dir:match("^(.*)/icons$")
    for _, d in ipairs{ root, dir, dir .. "/svg" } do if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end end
    local here, had, text = {}, {}, {}
    local function add(name, file, kind)
        local svg = file:match("%.svg$") and name:match("^[%w%._%-]+$") and read(file)
        if svg then here[name] = { svg = md5(svg), t = lfs.attributes(file, "modification") or 0, kind = kind } text[name] = svg end
    end
    for _, p in ipairs(programs) do add(p[1], p[2], "program") end
    if lfs.attributes(icons_dir, "mode") == "directory" then
        for f in lfs.dir(icons_dir) do
            local name = f:match("^(kos%..+)%.svg$")
            if name then add(name, icons_dir .. "/" .. f, "own") end
        end
    end
    for name, svg in (read(icons_dir .. "/shared.tsv") or ""):gmatch("([^\t\n]+)\t([^\n]+)") do had[name] = svg end
    local shared = IconShare.read()
    local tell, take = IconShare.plan(here, had, shared)
    if #tell == 0 and #take == 0 then return false end
    local taken, lines, changed = {}, {}, false
    for _, o in pairs(shared) do taken[o.code] = true end
    for _, name in ipairs(tell) do
        local e = here[name] or { svg = "-", t = os.time(), kind = "own" }
        local c = shared[name] and shared[name].code or code(name)
        if not c then c = IconShare.claim(name, taken) end
        taken[c] = true
        if text[name] and not lfs.attributes(dir .. "/svg/" .. e.svg .. ".svg") then write(dir .. "/svg/" .. e.svg .. ".svg", text[name]) end
        -- a file copied from elsewhere can be older than what it replaces; it is the newest wish all the same
        local t = shared[name] and math.max(e.t, shared[name].t + 1) or e.t
        lines[#lines + 1] = IconShare.line{ t = t, name = name, svg = e.svg, code = c, kind = e.kind }
        if e.kind == "own" then had[name] = e.svg end
    end
    for _, name in ipairs(take) do
        local o, file = shared[name], icons_dir .. "/" .. name .. ".svg"
        -- what is replaced here is kept in Q first
        if text[name] and not lfs.attributes(dir .. "/svg/" .. here[name].svg .. ".svg") then write(dir .. "/svg/" .. here[name].svg .. ".svg", text[name]) end
        if o.svg == "-" then
            os.remove(file)
            had[name], changed = "-", true
        else
            local svg = read(IconShare.file(o, dir)) -- the drawing may arrive after the line: then the next time
            if svg and md5(svg) == o.svg then
                if lfs.attributes(icons_dir, "mode") ~= "directory" then lfs.mkdir(icons_dir) end
                write(file, svg)
                had[name], changed = o.svg, true
            end
        end
    end
    if #lines > 0 then
        local f = io.open(dir .. "/" .. me .. ".icons", "ab")
        if f then f:write(table.concat(lines, "\n"), "\n") f:close() end
    end
    local rows = {}
    for name, svg in pairs(had) do rows[#rows + 1] = name .. "\t" .. svg end
    table.sort(rows)
    if lfs.attributes(icons_dir, "mode") == "directory" then write(icons_dir .. "/shared.tsv", table.concat(rows, "\n") .. "\n") end
    return changed
end

return IconShare
