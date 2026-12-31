-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every program in a very low window, a third of a small phone: what it shows is not higher than its room, so nothing lies on the window's bar.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Device = require("device")
require("apps/kos/scaling").install(Device) -- as on Android
local Registry, Windows, Q = require("apps/kos/appregistry"), require("apps/kos/windows"), require("apps/kos/ui/quantum")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local WindowContent = require("apps/kos/windowcontent")
--- A part that says it is lower than what is in it: the rest lies on what comes below.
local function higher(w, depth)
    if type(w) ~= "table" or depth > 6 or w._scroll_offset_y or w.initState then return end
    local h = w.getSize and w:getSize().h
    for _i, c in ipairs(w) do
        local ok, size = pcall(function() return c.getSize and c:getSize() end)
        if h and ok and size and size.h and size.h > h + 2 then return size.h .. " in " .. h end
        local below = higher(c, depth + 1)
        if below then return below end
    end
end
local skip = { book = true, files = true, corridor = true }
local apps, PART, OF = {}, (os.getenv("LOW_PART") or "1/1"):match("(%d+)/(%d+)")
for i, a in ipairs(Registry:getApps()) do if (a.plugin or a.wrapper_launch) and not skip[a.id] and i % OF == PART % OF then apps[#apps + 1] = a end end
local i = 0
local function next_()
    i = i + 1
    local app = apps[i]
    if not app then log(TAG:gsub("%-", " ", 1) .. ": " .. n .. " checks, " .. failed .. " failed") return UIManager:quit(0) end
    local before = {}
    for _, w in ipairs(Windows.list) do before[w] = true end
    pcall(Registry.launch, Registry, app, { new = true, force = true })
    UIManager:scheduleIn(0.3, function()
        for _, w in ipairs{ unpack(Windows.list) } do if not before[w] then
            w = w.moved_to or w
            if w.build then
                local room = Q.rows(3) - 2
                local ok, content = pcall(WindowContent.build, w, Device.screen:getWidth(), room)
                local over = ok and content and higher(content, 0)
                n = n + 1
                if not ok or over then failed = failed + 1 log("FAIL", app.id, over or tostring(content)) end
            end
            pcall(w.close, w, true)
        end end
        for k = #UIManager._window_stack, 2, -1 do local x = UIManager._window_stack[k] if x and not x.widget.toast and not x.widget.covers_fullscreen then pcall(UIManager.close, UIManager, x.widget) end end
        next_()
    end)
end
next_()
