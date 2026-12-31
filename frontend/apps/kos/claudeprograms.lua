-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Programs the user made with an AI (Claude Code, Gemini, ChatGPT…; all have ids "project:claude/<name>"), as apps of UniOS (desktop, Start, taskbar, Home and search).

The Android side ("All apps", zn.masih.apps) copies them into Q/Apps/Claude/<name>/ and lists them in apps.tsv in the
app's external files folder, one per line: label, kind, id ("project:claude/<name>"), separated by tabs. This module
only reads that list. Opening one hands its id to "All apps", which prepares the sandbox and runs the program.
They run only when the user taps them: `tap_only` keeps REST calls, voice and QUI from starting them.
]]
local Programs = {}

local PREFIX = "project:claude/"

--- Pure: the Claude programs in the text of apps.tsv, as { name, label, kind, project }.
function Programs.parse(text)
    local out, seen = {}, {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local label, kind, id = line:match("^([^\t]*)\t([^\t]*)\t([^\t]+)$")
        local name = id and id:sub(1, #PREFIX) == PREFIX and id:sub(#PREFIX + 1)
        if name and name:match("^[a-z0-9][a-z0-9%-]*$") and not seen[name] then
            seen[name] = true
            out[#out + 1] = { name = name, label = label:match("%S") and label or name, kind = kind, project = id }
        end
    end
    return out
end

--- Pure: the desktop's pins with programs not seen before added at the end, and the new list of seen ids.
-- Returns nil when nothing is new. A program the user took off the desktop stays off.
function Programs.newPins(apps, pins, seen)
    local known, pinned, new_pins, new_seen = {}, {}, {}, {}
    for i, id in ipairs(seen) do known[id] = true; new_seen[i] = id end
    for i, id in ipairs(pins) do pinned[id] = true; new_pins[i] = id end
    for _, app in ipairs(apps) do
        if app.tap_only and not known[app.id] then
            new_seen[#new_seen + 1] = app.id
            if not pinned[app.id] then new_pins[#new_pins + 1] = app.id end
        end
    end
    if #new_seen == #seen then return nil end
    return new_pins, new_seen
end

--- Puts programs that arrived since the last time on the desktop.
function Programs.toDesktop(apps)
    local Style = require("apps/kos/winstyle")
    local pins, seen = Programs.newPins(apps, Style.pins("kos_win_desktop"), G_reader_settings:readSetting("kos_claude_seen") or {})
    if not pins then return end
    G_reader_settings:saveSetting("kos_win_desktop", pins)
    G_reader_settings:saveSetting("kos_claude_seen", seen)
end

local function androidApp()
    local ok, a = pcall(require, "android")
    return ok and type(a) == "table" and a.app and a.app.activity and a.jni and a or nil
end

--- apps.tsv in getExternalFilesDir(null); nil outside Android.
function Programs.listFile()
    local a = androidApp()
    local dir = a and a.app.activity.externalDataPath
    if dir == nil then return nil end
    return require("ffi").string(dir) .. "/apps.tsv"
end

local cache = {}
--- The programs now. The file is read again when it changed.
function Programs.list()
    local file = Programs.listFile()
    local attr = file and require("libs/libkoreader-lfs").attributes(file)
    if not attr then return {} end
    local stamp = file .. ":" .. attr.modification .. ":" .. attr.size
    if cache.stamp ~= stamp then
        local f = io.open(file, "rb")
        if not f then return {} end
        cache = { stamp = stamp, list = Programs.parse(f:read("*a")) }
        f:close()
    end
    return cache.list
end

--- The picture a program brings itself, or nil.
function Programs.icon(name)
    local root = require("apps/kos/qfractal").here()
    local own = require("apps/kos/appicons").ownFile
    return own("icon.png", root .. "/Apps/Claude/" .. name)
end

--- Asks "All apps" to run a program. Returns false when Android refused (an older APK has no such screen).
function Programs.open(project)
    local NativeWindow = require("apps/kos/nativewindow")
    if NativeWindow.available() then -- "All apps" in a window prepares it, opens its window and closes itself
        local app = require("apps/kos/appregistry").app("allapps")
        return NativeWindow.open{ app = app, single = true, fresh = true, component = "zn.masih.apps.AppsActivity",
            extras = { ["zn.masih.apps.PLAY"] = project } } ~= nil
    end
    return Programs.screen("zn.masih.apps.AppsActivity", { ["zn.masih.apps.PLAY"] = project })
end

--- Opens a screen of this APK in a task of its own, with text extras (ASCII only: JNI's text is not plain UTF-8).
function Programs.screen(class_name, extras)
    local a = androidApp()
    if not a then return false end
    return a.jni:context(a.app.activity.vm, function(jni)
        local ffi = require("ffi")
        local env, activity = jni.env, a.app.activity.clazz
        local e = env[0]
        local NEW_TASK = 0x10000000
        local function failed()
            if e.ExceptionCheck(env) == 0 then return false end
            e.ExceptionClear(env)
            return true
        end
        -- All local references go away when the frame is popped.
        if e.PushLocalFrame(env, 32) ~= 0 then failed() return false end
        local class = e.FindClass(env, "android/content/Intent")
        local intent = e.NewObject(env, class, e.GetMethodID(env, class, "<init>", "()V"))
        local function call(name, signature, ...)
            e.CallObjectMethod(env, intent, e.GetMethodID(env, class, name, signature), ...)
        end
        call("setClassName", "(Landroid/content/Context;Ljava/lang/String;)Landroid/content/Intent;",
            activity, e.NewStringUTF(env, class_name))
        for name, value in pairs(extras) do
            call("putExtra", "(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;",
                e.NewStringUTF(env, name), e.NewStringUTF(env, value))
        end
        call("addFlags", "(I)Landroid/content/Intent;", ffi.cast("int32_t", NEW_TASK))
        local start = e.GetMethodID(env, e.GetObjectClass(env, activity), "startActivity", "(Landroid/content/Intent;)V")
        e.CallVoidMethod(env, activity, start, intent)
        local ok = not failed()
        e.PopLocalFrame(env, nil)
        return ok
    end)
end

--- Entries for AppRegistry:getApps().
function Programs.apps()
    local out, list = {}, Programs.list()
    if #list == 0 then return out end
    local _ = require("gettext")
    for i, p in ipairs(list) do
        -- no ":" or "/" in the id: it is also part of the name of the icon file the user can choose
        local id = "claude." .. p.name
        local function icon() -- the user's choice, else the program's own picture, else one from the set
            local AppIcons = require("apps/kos/appicons")
            return AppIcons.userFile("kos.app." .. id) or Programs.icon(p.name) or AppIcons.app({ id = id })
        end
        out[i] = {
            id = id,
            title = p.label,
            description = _("A program you made with an AI. It runs in its own sandbox."),
            icon_args = { file = icon() },
            icon_file = icon,
            order = 55,
            tap_only = true,
            wrapper_launch = function()
                if not Programs.open(p.project) then
                    require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
                        text = _("This program could not be opened. Update UniOS and try again.") })
                end
            end,
        }
    end
    return out
end

return Programs
