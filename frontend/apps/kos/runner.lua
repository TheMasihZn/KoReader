-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Runner: tap a compiled file (.kos, .zip, .record) and KOReader looks inside it for what can run,
then sends the run request to the system underneath (Android, or the Kindle's Linux).

What counts as runnable (inside a zip/.kos, or the file itself, or `run:` in a .record header):
  .apk        Android installs it (Android's installer asks)
  .kos        installs the one-file package (apps/kos/onlineupdate.lua)
  .sh         Android: Termux RUN_COMMAND when Termux is there, else sh; Kindle/Linux: sh
  .lua        runs inside KOReader
  .html .htm .pdf .png .jpg .mp4 .webm .mp3 …   Android opens it with its default app
A `.record` header may list commands: `run: <shell command>` or `run.1:`, `run.2:` … (in order).
Nothing runs without a tap on "Run" for that item.
]]

local DataStorage = require("datastorage")
local Device = require("device")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local Runner = {}

local MIME = {
    html = "text/html", htm = "text/html", pdf = "application/pdf", png = "image/png", jpg = "image/jpeg",
    jpeg = "image/jpeg", gif = "image/gif", svg = "image/svg+xml", mp4 = "video/mp4", webm = "video/webm",
    mkv = "video/x-matroska", mp3 = "audio/mpeg", ogg = "audio/ogg", txt = "text/plain", md = "text/markdown",
}

local function ext(p) return (p:match("%.([^./]+)$") or ""):lower() end
local function q(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

--- Kind of a path, or nil if it isn't runnable.
function Runner.kind(path)
    local e = ext(path)
    if e == "apk" or e == "kos" or e == "sh" or e == "lua" then return e end
    if MIME[e] then return "view" end
    return nil
end

local function isZip(file)
    local f = io.open(file, "rb"); if not f then return false end
    local sig = f:read(4); f:close()
    return sig == "PK\3\4"
end

--- The Record player activity inside the one APK (screenCam's RecordPlayerActivity).
Runner.PLAYER = "zn.masih.intellijcommunityandroid/io.github.themasihzn.screencam.RecordPlayerActivity"

--- Runnable items of a file: { { label, kind, entry (zip path) | path | cmd } }.
function Runner.scan(file)
    local items = {}
    if isZip(file) then
        local Archiver = require("ffi/archiver")
        local arc = Archiver.Reader:new()
        if arc:open(file) then
            for entry in arc:iterate() do
                if entry.mode == "file" then
                    local k = Runner.kind(entry.path)
                    if k then table.insert(items, { label = entry.path, kind = k, entry = entry.path }) end
                end
            end
            arc:close()
        end
    elseif ext(file) == "record" then
        local f = io.open(file, "rb")
        local text = f and f:read("*a") or ""
        if f then f:close() end
        local ok, RH = pcall(require, "apps/kos/recordheader")
        local header = ok and RH.split(text) or nil
        if type(header) == "table" then
            local keys = {}
            for k in pairs(header) do if k == "run" or k:match("^run%.%d+$") then table.insert(keys, k) end end
            table.sort(keys, function(a, b) return (tonumber(a:match("%d+")) or 0) < (tonumber(b:match("%d+")) or 0) end)
            for _, k in ipairs(keys) do
                table.insert(items, { label = tostring(header[k]), kind = "cmd", cmd = tostring(header[k]) })
            end
        end
    end
    local k = Runner.kind(file)
    if k and k ~= "kos" then table.insert(items, 1, { label = file:match("[^/]+$"), kind = k, path = file }) end
    table.sort(items, function(a, b) return a.label < b.label end)
    if ext(file) == "record" and Device:isAndroid() then
        -- the one APK's Record player: every part in its own window, all on one clock
        table.insert(items, 1, { label = "Play all parts together", kind = "player", path = file })
    end
    return items
end

--- Extracts a zip entry to the cache. Returns its path.
local function extract(file, entry)
    local dir = DataStorage:getDataDir() .. "/cache/runner"
    require("util").makePath(dir)
    local out = dir .. "/" .. entry:gsub("[/\\]", "_")
    local Archiver = require("ffi/archiver")
    local arc = Archiver.Reader:new()
    if not arc:open(file) then return nil end
    local ok = arc:extractToPath(entry, out)
    arc:close()
    return ok and out or nil
end

local function shell(cmd)
    logger.info("Runner:", cmd)
    local rc = os.execute(cmd .. " >/dev/null 2>&1")
    return rc == 0 or rc == true
end

--- Sends one item's run request to the system. Returns ok, message.
function Runner.run(file, item)
    local path = item.path or (item.entry and extract(file, item.entry))
    if item.kind ~= "cmd" and not path then return false, "could not unpack " .. tostring(item.label) end
    local android = Device:isAndroid()
    if item.kind == "kos" then
        local OnlineUpdate = require("apps/kos/onlineupdate")
        local n, err = OnlineUpdate.install(path)
        return n ~= nil, n and ("installed " .. n .. " files; restart UniOS") or tostring(err)
    elseif item.kind == "lua" then
        local chunk, err = loadfile(path)
        if not chunk then return false, err end
        local ok, res = pcall(chunk)
        return ok, ok and "ran " .. item.label or tostring(res)
    elseif item.kind == "apk" then
        if not android then return false, "an APK installs on Android: " .. path end
        return shell("am start -a android.intent.action.VIEW -t application/vnd.android.package-archive -d " .. q("file://" .. path)), "Android installer opened"
    elseif item.kind == "sh" or item.kind == "cmd" then
        local cmd = item.kind == "cmd" and item.cmd or ("sh " .. q(path))
        if android and lfs.attributes("/data/data/com.termux", "mode") then
            -- Termux runs it in its own environment (needs allow-external-apps=true in termux.properties)
            local ok = shell("am startservice --user 0 -n com.termux/com.termux.app.RunCommandService"
                .. " -a com.termux.RUN_COMMAND --es com.termux.RUN_COMMAND_PATH /data/data/com.termux/files/usr/bin/sh"
                .. " --esa com.termux.RUN_COMMAND_ARGUMENTS " .. q("-c," .. cmd:gsub(",", "\\,"))
                .. " --ez com.termux.RUN_COMMAND_BACKGROUND false")
            if ok then return true, "sent to Termux" end
        end
        return shell("sh -c " .. q(cmd)), "ran " .. item.label
    elseif item.kind == "player" then
        local uri = q("file://" .. path)
        return shell("am start -n " .. Runner.PLAYER .. " -a android.intent.action.VIEW -d " .. uri)
            or shell("am start -a android.intent.action.VIEW -t application/x-record -d " .. uri), "Record player opened"
    elseif item.kind == "view" then
        if android then
            -- another maker's program: in Android's small window (5 = freeform) where the phone has one
            local view = " -a android.intent.action.VIEW -t " .. MIME[ext(path)] .. " -d " .. q("file://" .. path)
            return shell("am start --windowingMode 5" .. view) or shell("am start" .. view), "opened " .. item.label
        end
        return false, "no app on this system for " .. item.label
    end
    return false, "nothing to run"
end

--- Shows what can run in `file`, one Run button per item. Returns false if nothing can.
function Runner.show(file)
    local items = Runner.scan(file)
    if #items == 0 then return false end
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local InfoMessage = require("ui/widget/infomessage")
    local _ = require("gettext")
    local dialog
    local buttons = {}
    for _, it in ipairs(items) do
        table.insert(buttons, {{ text = "▶ " .. it.label .. "  (" .. it.kind .. ")", align = "left", callback = function()
            UIManager:close(dialog)
            local ok, msg = Runner.run(file, it)
            UIManager:show(InfoMessage:new{ text = tostring(msg), icon = ok and nil or "notice-warning", timeout = ok and 3 or nil })
        end }})
    end
    dialog = ButtonDialog:new{ title = _("Run what is inside") .. "\n" .. (file:match("[^/]+$") or file), buttons = buttons }
    UIManager:show(dialog)
    return true
end

return Runner
