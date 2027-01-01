-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The words on the buttons of Live state and of the 3D room can be read in a small window too, and every button answers.
dofile(DIR .. "/pre.lua")
local UIManager, Screen = require("ui/uimanager"), require("device").screen
G_reader_settings:saveSetting("kos_ui_scale", 170) -- the letters of a phone
require("apps/kos/scaling").install(require("device"))
local Windows, Registry = require("apps/kos/windows"), require("apps/kos/appregistry")
local READABLE = require("apps/kos/infospace").READABLE
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
--- Every button with a word in a widget, from above.
local function buttons(root)
    local found, seen = {}, {}
    local function look(w, depth)
        if type(w) ~= "table" or seen[w] or depth > 40 then return end
        seen[w] = true
        if w.label_widget and w.text and w.callback then found[#found + 1] = w end
        for i = 1, #w do look(w[i], depth + 1) end
    end
    look(root, 0)
    return found
end
local function size(b) return b.label_widget.face and b.label_widget.face.orig_size or 0 end
local top
local steps = {}
for _, id in ipairs{ "livestate", "voxelroom" } do
    local before
    steps[#steps + 1] = function() before = {} for _, w in ipairs(Windows.list) do before[w] = true end Registry:launch(Registry.app(id), { new = true }) end
    steps[#steps + 1] = function() end
    steps[#steps + 1] = function()
        top = nil
        for _, w in ipairs(Windows.list) do if not before[w] then top = w end end
        check(top ~= nil, id .. " opens") if not top then return end
        local w, h = math.floor(Screen:getWidth() * 0.55), math.floor(Screen:getHeight() * 0.4)
        top = Windows.place(top, "float", { want = { x = Screen:getWidth() - w, y = 100, w = w, h = h } })
        UIManager:forceRePaint()
        local list = buttons(top)
        check(#list >= 9, id .. " shows its buttons: " .. #list)
        local right, low = 0, 0
        for _, b in ipairs(list) do
            check(size(b) >= READABLE, id .. ", " .. b.text .. " can be read: " .. size(b))
            if b.dimen and b.dimen.y then right, low = math.max(right, b.dimen.x + b.dimen.w), math.max(low, b.dimen.y + b.dimen.h) end
        end
        log(id, "buttons end at", tostring(right), tostring(low), "of", tostring(Screen:getWidth()), tostring(Screen:getHeight()), "window", tostring(top.dimen))
        if os.getenv("SHOT") then Screen:shot(os.getenv("SHOT") .. id .. ".png") end
        if id == "voxelroom" then -- its picture is drawn by C code, which sees no file that waits for the user's permission
            local data = require("datastorage"):getDataDir()
            check(require("libs/libkoreader-lfs").attributes(data .. "/cache/room_preview.svg", "mode") == "file", "the room's picture lies in our own folder")
        end
        local names = {}
        for _, b in ipairs(list) do if b.text ~= "Type…" then names[#names + 1] = b.text:gsub("[%d%.]+m$", "") end end
        for _, name in ipairs(names) do
            for _, b in ipairs(buttons(top)) do
                if b.text:sub(1, #name) == name and b.enabled then
                    local ok, err = pcall(b.callback) UIManager:forceRePaint()
                    check(ok, id .. ", " .. name .. " answers: " .. tostring(err))
                    break
                end
            end
        end
    end
end
local function run(i)
    if not steps[i] then log(TAG, n .. " checks, " .. failed .. " failed") UIManager:quit(failed == 0 and 0 or 1) return end
    local ok, err = xpcall(steps[i], debug.traceback) if not ok then check(false, err) end
    UIManager:scheduleIn(0.6, function() run(i + 1) end)
end
UIManager:scheduleIn(1, function() run(1) end)
