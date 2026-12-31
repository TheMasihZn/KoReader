-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A second bar right above the first one while a finger rests (masih, 2026-12-31 17:26). It lies over nothing: it takes the row of the bar above
the buttons, which the messages have otherwise (apps/kos/statusline.lua). The finger stays down and goes left or right to what it wants;
lifted, that is done. Lifted without having moved, nothing is done. Who rests as long again gets the next menu in the same row.

    HoldRow.open(title, { items, items2, … }, repaint)    items = { { text, callback }, … }; the name of the thing stands first
    HoldRow.now                                           what is shown, or nil
    HoldRow.paint(p, w, h)
    HoldRow.cell(x, w, n, right)                          pure: which of n + 1 cells lies at x; 0 = the name, on the side of the hand
]]

local HoldRow = {}

function HoldRow.cell(x, w, n, right)
    local i = math.max(0, math.min(n, math.floor(x / (w / (n + 1)))))
    return right and n - i or i
end

local function hand() return require("apps/kos/ui/focus").hand() ~= "left" end

local function close(row)
    if HoldRow.now ~= row then return end
    HoldRow.now = nil
    local UIManager = require("ui/uimanager")
    UIManager:unschedule(row.next_)
    UIManager:close(row.catch)
    row.repaint()
end

function HoldRow.open(title, levels, repaint)
    local UIManager, Geom = require("ui/uimanager"), require("ui/geometry")
    local Screen = require("device").screen
    if HoldRow.now then close(HoldRow.now) end
    local row = { title = title, levels = {}, level = 1, repaint = repaint }
    for _i, items in ipairs(levels) do if #items > 0 then row.levels[#row.levels + 1] = items end end
    if #row.levels == 0 then row.levels[1] = {} end
    local wait = require("ui/time").to_s(require("device/gesturedetector").ges_hold_interval)
    function row.next_()
        if row.selected or row.level >= #row.levels then return end
        row.level = row.level + 1
        repaint()
        UIManager:scheduleIn(wait, row.next_)
    end
    local from
    -- All touches are its own until the finger is lifted, wherever it goes.
    row.catch = require("ui/widget/widget"):new{ toast = true, invisible = true, owns_touch = true, dimen = Geom:new{ x = 0, y = 0, w = 0, h = 0 },
        paintTo = function() end,
        handleEvent = function(_c, event)
            if event.handler ~= "onGesture" then return false end
            local ges = event.args[1]
            local name, x = ges.ges, ges.pos and ges.pos.x
            if name == "hold" then return true end
            if name == "touch" then close(row) return false end -- the finger was lifted without a word
            if x and (name == "hold_pan" or name == "pan") then
                from = from or ges.start_pos and ges.start_pos.x or x
                if row.selected or math.abs(x - from) > require("apps/kos/winstyle").q(1) / 2 then
                    local at = HoldRow.cell(x, Screen:getWidth(), #row.levels[row.level], hand())
                    if at ~= row.selected then row.selected = at repaint() end
                end
                return true
            end
            local item = row.selected and row.levels[row.level][row.selected]
            close(row)
            if item then item.callback() end
            return true
        end }
    HoldRow.now = row
    UIManager:show(row.catch)
    UIManager:scheduleIn(wait, row.next_)
    repaint()
end

function HoldRow.paint(p, w, h)
    local row, right = HoldRow.now, hand()
    local items = row.levels[row.level]
    local n = #items
    local cell = w / (n + 1)
    local size = 12
    for i = 0, n do
        while size > 7 and p:measure(i == 0 and row.title or items[i].text, { size = size }) > cell - 4 do size = size - 1 end
    end
    for i = 0, n do
        local x = math.floor((right and n - i or i) * cell)
        p:text(i == 0 and row.title or items[i].text, x + 2, 0, math.floor(cell) - 4, (i == 0 or row.selected and row.selected ~= i) and p.c.text2 or p.c.text,
            { size = size, middle = h, align = "center" })
        if i > 0 and row.selected == i then p:rect(x + 2, h - 3, math.floor(cell) - 4, 3, p.c.accent) end
    end
end

return HoldRow
