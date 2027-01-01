-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Values that are written twice, cut, or painted over (masih, 2027-01-01: the number stands in the knob and is written nowhere else). Used by the
-- window tests `knob` and `audit`: wrong(window) → a list of what is wrong, and how many values were looked at.
local Values = require("apps/kos/ui/values")
local TextWidget = require("ui/widget/textwidget")

local function parts(w, out, done, depth)
    if type(w) ~= "table" or done[w] or depth > 40 then return out end
    done[w] = true
    if w.items and w.specs and w.measure then out.panels[#out.panels + 1] = w end
    if w.rectNow and w.now and w.length then out.bars[#out.bars + 1] = w end
    for i = 1, #w do parts(w[i], out, done, depth + 1) end
    return out
end

--- What `paint` writes: text, left, right, and the middle of its line.
local function written(paint)
    local out, was = {}, TextWidget.paintTo
    TextWidget.paintTo = function(t, bb, x, y)
        local s = t:getSize()
        out[#out + 1] = { text = tostring(t.text or ""), x = x, r = x + s.w, y = y + s.h / 2, bold = t.bold, cut = t:isTruncated() }
        return was(t, bb, x, y)
    end
    local ok, err = pcall(paint)
    TextWidget.paintTo = was
    assert(ok, err)
    return out
end

return function(window, name)
    local bad, looked = {}, 0
    local found = parts(window, { panels = {}, bars = {} }, {}, 0)
    if not (found.panels[1] or found.bars[1]) or not window.dimen or not window.dimen.x then return bad, 0 end
    local all = written(function() window:paintTo(require("device").screen.bb, window.dimen.x, window.dimen.y) end)
    local function wrong(...) bad[#bad + 1] = name .. ": " .. table.concat({ ... }, " ") end
    for _i, panel in ipairs(found.panels) do
        for _j, c in ipairs(panel.items) do
            if c.name_w and c.left + c.name_w > panel.width then wrong(c.spec.name, "is cut") end
            if c.knob and panel:seen(c) then
                looked = looked + 1
                local value, times, mine = Values.fmt(panel:value(c)), 0, nil
                local left = require("apps/kos/ui/grid").near(panel.dimen.x) + c.left
                for _k, t in ipairs(all) do -- in its own box, and anywhere in the window right after its name
                    local inside = t.x >= left - 2 and t.r <= left + math.max(c.box.w, c.x + c.w) + 2 and math.abs(t.y - (panel.dimen.y + c.top - panel.offset + c.box.h / 2)) < c.box.h / 2 + 2
                    if inside and t.text == value then times, mine = times + 1, t.bold and t or mine end
                    if t.text:find(c.spec.name, 1, true) and (" " .. t.text .. " "):find("[ =]" .. value:gsub("%p", "%%%0") .. "[ ,;]") then times = times + 1 end
                end
                if mine and mine.cut then wrong(c.spec.name, value, "is cut") end
                if times ~= 1 then wrong(c.spec.name, value, "is written", times, "times") end
                if mine then
                    local r = mine.r + c.unit_w
                    if mine.x < left + c.x - 1 or r > left + c.x + c.w + 1 or r > panel.dimen.x + panel.width + 1 then wrong(c.spec.name, value, "does not fit into its control") end
                    for _k, t in ipairs(all) do
                        if t ~= mine and t.text ~= c.spec.unit and t.x < r and t.r > mine.x and math.abs(t.y - mine.y) < 8 then wrong(c.spec.name, value, "lies on", t.text) end
                    end
                end
            end
        end
    end
    for _i, bar in ipairs(found.bars) do
        local r = bar:rectNow()
        if r and not bar.at then
            looked = looked + 1
            local x, times = bar.dimen.x + r.x, 0
            for _k, t in ipairs(all) do
                if t.x >= x - 1 and t.r <= x + r.w + 1 and bar.knob and t.text == bar.knob.text then times = times + 1 end
            end
            if times ~= 1 then wrong("the moment", bar.knob and bar.knob.text or "?", "is written", times, "times") end
            if bar.knob and bar.knob.w > r.w then wrong("the moment", bar.knob.text, "is wider than its strip") end
        end
    end
    return bad, looked
end
