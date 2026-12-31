-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The look and the line under lists: functions/uniosTheme.function and functions/seekBar.function.
    luajit tests/kos/skytest.lua
]]
package.path = "frontend/?.lua;" .. package.path
local n = 0
local function check(ok, what) n = n + 1 assert(ok, what) end

local Sky = require("apps/kos/ui/sky")
for _, dark in ipairs{ true, false } do
    for i = 0, 20 do
        for j = 0, 20 do
            local c = Sky.at(i / 20, j / 20, dark, 0.45)
            check(not (c[1] > 240 and c[2] > 240 and c[3] > 240), "nowhere white")
            check(c[3] >= c[2] and c[2] >= c[1], "blue")
            local d = Sky.at(i / 20, math.min(1, j / 20 + 0.01), dark, 0.45)
            for k = 1, 3 do check(math.abs(c[k] - d[k]) < 2.5, "no step") end
        end
    end
end
-- text on it: contrast of at least 7 (WCAG AAA) everywhere
local function light(c)
    local l = {}
    for i = 1, 3 do local v = c[i] / 255 l[i] = v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * l[1] + 0.7152 * l[2] + 0.0722 * l[3]
end
local function contrast(a, b) a, b = light(a), light(b) return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05) end
for j = 0, 10 do
    check(contrast({ 255, 255, 255 }, Sky.at(0.5, j / 10, true)) > 7, "white text on the night")
    check(contrast({ 27, 27, 27 }, Sky.at(0.5, j / 10, false)) > 7, "black text on the day")
end

-- the pure half of the line under lists, without KOReader
local stub = setmetatable({}, { __index = function() return function() return {} end end })
for _, m in ipairs{ "ffi/blitbuffer", "ui/font", "ui/geometry", "ui/gesturerange", "ui/widget/textwidget", "ui/uimanager" } do package.loaded[m] = stub end
package.loaded["device"] = { screen = stub }
package.loaded["ui/widget/container/inputcontainer"] = { extend = function(_, o) return o end }
local SeekBar = require("apps/kos/ui/seekbar")
for pages = 1, 40 do
    check(SeekBar.pageAt(0, pages) == 1 and SeekBar.pageAt(1, pages) == pages, "both ends are reached")
    local last = 0
    for i = 0, 200 do
        local page = SeekBar.pageAt(i / 200, pages)
        check(page == math.floor(page) and page >= last and page - last <= 1 + math.floor(pages / 200) and page <= pages, "page after page")
        last = page
    end
    for page = 1, pages do
        local at, size = SeekBar.mark(300, (page - 1) / pages, 1 / pages, 20)
        check(at >= 0 and at + size <= 300 + 1e-9 and size >= 20, "the mark stays on the line")
        if page == pages then check(math.abs(at + size - 300) < 1e-6, "the last page is at the end") end
        if pages <= 15 then check(SeekBar.pageAt((at + size / 2) / 300, pages) == page, "a tap on the mark stays on the page") end
    end
end
print("sky and seek bar ok, " .. n .. " checks")
