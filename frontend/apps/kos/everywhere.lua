-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What is installed on one Q is installed on all of them (functions/installEverywhere.function). A program from a .zip is kept in
<Q>/packages/programs, which every Q of the user gets with its next sync or at once from a paired device; there it is installed too.
Modules of UniOS (UniOS-<id>-<version>.qap) lie in <Q>/packages itself and need nothing more: UniOS checks their signature.

    Everywhere.keep(zip)             after an installation here: the package goes to all others. Returns its name in the folder
    Everywhere.waiting()             { { name =, path =, sha =, program = }, … }: came from another Q, not installed here yet
    Everywhere.install(item)         → true, or nil and why
    Everywhere.arrived(name, sha)    a paired device says over the secured line that its user installed this: no question is asked
    Everywhere.announce              fn(name, sha), set by whoever has that line; called by keep()

A program from a .zip carries no signature, and other apps can write into the folder too. So what only lies there is offered
(App installer), and only what a paired device vouches for, with its checksum, is installed by itself.
Setting kos_everywhere = { [sha] = "here" | "no" }: a program that was removed here doesn't come back by itself.
]]

local Everywhere = { announce = nil, MOST = 50 * 1024 * 1024 }

--- Pure: "dice", the checksum -> the name in the folder; and back: the program and the first 12 digits.
function Everywhere.name(program, sha) return ("%s-%s.zip"):format(program:gsub("[^%w_%.]", "_"), sha:sub(1, 12)) end
function Everywhere.parse(name)
    local program, sha = name:match("^([%w_%.]+)%-(%x%x%x%x%x%x%x%x%x%x%x%x)%.zip$")
    if program and program:sub(1, 1) ~= "." then return program, sha end
end

local function lfs() return require("libs/libkoreader-lfs") end
local function folder() return require("apps/kos/qfractal").here() .. "/packages/programs" end
local function known() return G_reader_settings:readSetting("kos_everywhere") or {} end
local function remember(sha, state)
    local t = known()
    t[sha:sub(1, 12)] = state
    G_reader_settings:saveSetting("kos_everywhere", t)
end

local function read(path)
    local size = lfs().attributes(path, "size")
    if not size or size > Everywhere.MOST then return end
    local f = io.open(path, "rb")
    if not f then return end
    local s = f:read("*a")
    f:close()
    return s
end

local function shaOf(bytes) return require("ffi/sha2").sha256(bytes) end
local function Installer() return Everywhere.installer end -- plugins/appinstaller.koplugin

function Everywhere.keep(zip, programs)
    local bytes = read(zip)
    if not bytes then return nil, "too large" end
    local sha = shaOf(bytes)
    remember(sha, "here")
    local name = Everywhere.name(programs[1], sha)
    local path = folder() .. "/" .. name
    if not lfs().attributes(path, "mode") then
        require("util").makePath(folder())
        local f, why = io.open(path .. ".qpart", "wb") -- no sync takes half a file
        if not f then return nil, why end
        local ok = f:write(bytes)
        f:close()
        if not ok or not os.rename(path .. ".qpart", path) then return nil, "could not be written" end
    end
    if Everywhere.announce then pcall(Everywhere.announce, name, sha) end
    return name
end

function Everywhere.waiting()
    local out, dir, done = {}, folder(), known()
    if lfs().attributes(dir, "mode") ~= "directory" then return out end
    for name in lfs().dir(dir) do
        local program, sha = Everywhere.parse(name)
        if program and not done[sha] then out[#out + 1] = { name = name, path = dir .. "/" .. name, program = program, sha = sha } end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

--- sha: the whole checksum when somebody vouches for it, else the one in the name is compared.
function Everywhere.install(item, sha)
    local bytes = read(item.path)
    if not bytes then return nil, "cannot be read" end
    local real = shaOf(bytes)
    if real ~= (sha or real) or real:sub(1, 12) ~= item.sha then return nil, "it is not the file that was installed" end
    local found = Installer().inspect(item.path)
    if not found then return nil, "no program in it" end
    for _, plugin in ipairs(found) do
        local ok, why = Installer().install(item.path, plugin)
        if not ok then return nil, why end
    end
    remember(real, "here")
    return true
end

function Everywhere.refuse(item) remember(item.sha, "no") end

function Everywhere.arrived(name, sha)
    local program, short = Everywhere.parse(name)
    if not program or type(sha) ~= "string" or #sha ~= 64 or sha:sub(1, 12) ~= short then return nil, "not a package" end
    if known()[short] then return true end
    local ok, why = Everywhere.install({ name = name, path = folder() .. "/" .. name, program = program, sha = short }, sha)
    if ok then
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{ timeout = 5,
            text = require("ffi/util").template(require("gettext")("%1 was installed on another device and is now here too. It starts after UniOS is restarted."), program) })
    end
    return ok, why
end

return Everywhere
