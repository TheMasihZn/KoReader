-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Who may run shell (uid 2000) commands through the UniOS Shell Bridge (`apps/kos/privgate.lua`).

`android.privShell` and `android.privGrantSelf` are wrapped once, at start. A call runs at once only
when the code that called it directly is one of the core modules in CORE_CALLERS and no frame on
the Lua call stack comes from outside core UniOS (shipped `frontend/`, `base/`, `ffi/` files
and the CORE_PLUGINS). Anything else (other plugins, extra plugin folders, files a `.kos` package
or an online update installed, code loaded from a string, or a caller hidden by a tail call or a
scheduled callback) gets a dialog that shows who asks and the exact command, with Cancel / Run
once / Always allow this command for this package. Until someone answers, the call returns exit
code -13 ("needs-confirmation"); pass `on_done` to get the real result later.

Files a package installs are listed in the setting `kos_package_files` (path -> package name) by
`apps/kos/onlineupdate.lua`, so they count as that package even under `frontend/`. Packages cannot
replace this file, privshell.lua or onlineupdate.lua (see PROTECTED).

This is a guard rail, not a sandbox: every plugin shares one LuaJIT state with FFI, so determined
code could still reach JNI itself. It stops accidental and casual use, and makes every grant visible.
]]

local PrivGate = {}

--- Plugins that are part of UniOS and may use the bridge without asking.
PrivGate.CORE_PLUGINS = {
    ["privbridge.koplugin"] = true,
    ["quicktoggles.koplugin"] = true,
}

--- The files whose code may call the bridge directly without asking.
PrivGate.CORE_CALLERS = {
    ["plugins/privbridge.koplugin/main.lua"] = true,
    ["plugins/quicktoggles.koplugin/main.lua"] = true,
}

--- Files a package may never replace (they enforce this gate).
PrivGate.PROTECTED = {
    ["frontend/apps/kos/privgate.lua"] = true,
    ["frontend/apps/kos/privshell.lua"] = true,
    ["frontend/apps/kos/onlineupdate.lua"] = true,
    ["frontend/device/android/device.lua"] = true,
}

PrivGate.PACKAGE_FILES_KEY = "kos_package_files"
PrivGate.ALLOW_KEY = "kos_privshell_allow" -- { [origin id] = { [command] = true } }
PrivGate.NEEDS_CONFIRMATION = -13

local SELF = {
    ["frontend/apps/kos/privgate.lua"] = true,
    ["frontend/apps/kos/privshell.lua"] = true,
}

local function settings()
    return rawget(_G, "G_reader_settings")
end

local function readSetting(key)
    local s = settings()
    return s and s:readSetting(key) or nil
end

--- KOReader's own folder, to turn absolute chunk names into relative ones.
local root_prefix
local function rootPrefix()
    if root_prefix == nil then
        local ok, lfs = pcall(require, "libs/libkoreader-lfs")
        local dir = ok and lfs and lfs.currentdir and lfs.currentdir() or ""
        root_prefix = dir ~= "" and (dir:gsub("\\", "/"):gsub("/$", "") .. "/") or false
    end
    return root_prefix
end

--- Chunk name ("@./frontend/x.lua", "@/abs/path.lua", "=stdin") -> relative path, or nil.
function PrivGate.relpath(source)
    if type(source) ~= "string" or source:sub(1, 1) ~= "@" then return nil end
    local p = source:sub(2):gsub("\\", "/")
    local pre = rootPrefix()
    if pre and p:sub(1, #pre) == pre then p = p:sub(#pre + 1) end
    while p:sub(1, 2) == "./" do p = p:sub(3) end
    return p
end

--- Classifies one chunk name: { trusted = bool, id = "core" | "package:<n>" | "plugin:<n>" | "code:<src>" }.
function PrivGate.origin(source, package_files)
    if source == "=[C]" then return { trusted = true, id = "core", c = true } end
    local rel = PrivGate.relpath(source)
    if not rel then
        return { trusted = false, id = "code:" .. tostring(source):sub(1, 60) }
    end
    package_files = package_files or readSetting(PrivGate.PACKAGE_FILES_KEY) or {}
    local pkg = package_files[rel]
    if pkg then return { trusted = false, id = "package:" .. tostring(pkg), path = rel } end
    local plugin = rel:match("^plugins/([^/]+%.koplugin)/")
    if plugin then
        if PrivGate.CORE_PLUGINS[plugin] then return { trusted = true, id = "core", path = rel } end
        return { trusted = false, id = "plugin:" .. plugin:gsub("%.koplugin$", ""), path = rel }
    end
    if not rel:find("^/") and not rel:find("%.%.") and (rel:find("^frontend/") or rel:find("^base/")
        or rel:find("^ffi/") or rel:find("^[%w_%-]+%.lua$")) then
        return { trusted = true, id = "core", path = rel }
    end
    local other = rel:match("([^/]+%.koplugin)/")
    if other then return { trusted = false, id = "plugin:" .. other:gsub("%.koplugin$", ""), path = rel } end
    return { trusted = false, id = "code:" .. rel, path = rel }
end

--- The first untrusted frame on the stack (the asker), or the core origin when there is none.
function PrivGate.caller(getinfo, package_files)
    getinfo = getinfo or debug.getinfo
    package_files = package_files or readSetting(PrivGate.PACKAGE_FILES_KEY) or {}
    local level, immediate = 2, nil
    while true do
        local info = getinfo(level, "S")
        if not info then break end
        local src = info.source
        local rel = PrivGate.relpath(src)
        local skip = src == "=(tail call)" or src == "=?" or src == "=[C]"
            or (rel and SELF[rel] and not package_files[rel])
        if not skip then
            local o = PrivGate.origin(src, package_files)
            if not o.trusted then return o end
            immediate = immediate or o
        end
        level = level + 1
    end
    if immediate and immediate.path and PrivGate.CORE_CALLERS[immediate.path] then
        return { trusted = true, id = "core", path = immediate.path }
    end
    -- only core frames, but not called by a core caller: a tail call or a scheduled callback hid
    -- who asked. Ask, but never offer "always" for it.
    return { trusted = false, id = "code:" .. (immediate and immediate.path or "?"), hidden = true }
end

function PrivGate.isAlwaysAllowed(id, cmd)
    local allow = readSetting(PrivGate.ALLOW_KEY) or {}
    return type(allow[id]) == "table" and allow[id][cmd] == true
end

function PrivGate.allowAlways(id, cmd)
    local s = settings()
    if not s then return end
    local allow = s:readSetting(PrivGate.ALLOW_KEY) or {}
    allow[id] = allow[id] or {}
    allow[id][cmd] = true
    s:saveSetting(PrivGate.ALLOW_KEY, allow)
    if s.flush then pcall(s.flush, s) end
end

--- "allow" or "confirm" for `cmd` asked by `origin`.
function PrivGate.decide(origin, cmd)
    if origin.trusted then return "allow" end
    if not origin.hidden and PrivGate.isAlwaysAllowed(origin.id, cmd) then return "allow" end
    return "confirm"
end

local function describe(id)
    local kind, name = id:match("^(%w+):(.*)$")
    if kind == "package" then return "The package \"" .. name .. "\"" end
    if kind == "plugin" then return "The plugin \"" .. name .. "\"" end
    return "Code that could not be identified (reached through " .. (name or id) .. ")"
end

--- "Always allow" is only remembered for a named package or plugin.
local function rememberable(origin)
    return not origin.hidden and (origin.id:find("^package:") or origin.id:find("^plugin:")) ~= nil
end

--- Shows the dialog; answer(choice) with "once", "always" or "cancel". Replaceable for tests.
function PrivGate._ask(origin, cmd, answer)
    local ok_ui, UIManager = pcall(require, "ui/uimanager")
    if not ok_ui then return answer("cancel") end
    local _ = require("gettext")
    local text = describe(origin.id) .. _(" wants to run this command as shell (uid 2000):") .. "\n\n" .. cmd
    if rememberable(origin) then
        local MultiConfirmBox = require("ui/widget/multiconfirmbox")
        UIManager:show(MultiConfirmBox:new{
            text = text,
            choice1_text = _("Run once"),
            choice1_callback = function() answer("once") end,
            choice2_text = _("Always allow this command for this package"),
            choice2_callback = function() answer("always") end,
            cancel_callback = function() answer("cancel") end,
        })
    else
        local ConfirmBox = require("ui/widget/confirmbox")
        UIManager:show(ConfirmBox:new{
            text = text,
            ok_text = _("Run once"),
            ok_callback = function() answer("once") end,
            cancel_callback = function() answer("cancel") end,
        })
    end
end

local function pendingWire(origin, cmd)
    return PrivGate.NEEDS_CONFIRMATION .. "\tneeds-confirmation\n" .. describe(origin.id)
        .. " asked to run: " .. cmd .. "\nWaiting for a yes on the screen."
end

--- Wraps one raw function `raw(arg)` -> wire. `label(arg)` is the command shown and remembered.
local function gated(raw, label)
    return function(arg, on_done)
        local cmd = label(arg)
        local origin = PrivGate.caller()
        if PrivGate.decide(origin, cmd) == "allow" then
            local wire = raw(arg)
            if type(on_done) == "function" then on_done(wire) end
            return wire
        end
        PrivGate._ask(origin, cmd, function(choice)
            local wire
            if choice == "once" or choice == "always" then
                if choice == "always" and rememberable(origin) then PrivGate.allowAlways(origin.id, cmd) end
                wire = raw(arg)
            else
                wire = "-1\tdenied\nNot allowed: " .. cmd
            end
            if type(on_done) == "function" then on_done(wire) end
        end)
        return pendingWire(origin, cmd)
    end
end

--- Wraps android.privShell / android.privGrantSelf once. Safe to call many times.
function PrivGate.install(android)
    if type(android) ~= "table" or android._privgate then return android end
    if type(android.privShell) == "function" then
        android.privShell = gated(android.privShell, function(cmd) return tostring(cmd) end)
    end
    if type(android.privGrantSelf) == "function" then
        local raw = android.privGrantSelf
        android.privGrantSelf = gated(function() return raw() end,
            function() return "pm grant <this app> WRITE_SECURE_SETTINGS DUMP READ_LOGS" end)
    end
    android._privgate = true
    return android
end

return PrivGate
