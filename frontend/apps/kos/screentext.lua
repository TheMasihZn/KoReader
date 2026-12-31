-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What stands on the screen, as text and places, read from the program itself: no picture, no guessing.

    ScreenText.scan()           { { text, x, y, w, h, kind, window, widget, button, dx, dy }, … } in reading order of painting
    ScreenText.under(list, x, y)    the uppermost thing at a point, or the nearest in the same line, or nil
    ScreenText.named(list, name)    the button or line a person means by this name, or nil
    ScreenText.between(list, a, b)  the things from one point to another, in reading order

`kind`: "text" (one line or a paragraph), "button" (something to press: `button` is its rectangle), "icon" (a button
with a picture only: `icon` is its name), "book" (a line of the open book), "field" (text one can edit). `dx`, `dy`:
where the window's own corner is (a window can be a part of the screen, apps/kos/subscreen.lua). A password field,
hidden or shown as plain text, is never read: it comes as "field" without text.

How: the visible windows are painted once more, into a buffer nobody sees, and the text widgets tell what they draw.
So it is always exactly what is seen; nothing runs while nobody asks. Other Android apps are not read.
]]

local ScreenText = {}

local UTF8 = "[%z\1-\127\194-\244][\128-\191]*"

local function clean(s) return (tostring(s or ""):gsub("[%z\1-\31\127]+", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end

---------------------------------------------------------------- pure

local function inside(r, x, y) return x >= r.x and y >= r.y and x < r.x + r.w and y < r.y + r.h end

function ScreenText.under(list, x, y)
    local near, distance
    for i = #list, 1, -1 do
        local e = list[i]
        if inside(e.button or e, x, y) then return e end
        if y >= e.y and y < e.y + e.h then
            local d = x < e.x and e.x - x or x - (e.x + e.w)
            if not distance or d < distance then near, distance = e, d end
        end
    end
    return near
end

local function key(s)
    local ok, VC = pcall(require, "apps/kos/voicecommands")
    return ok and VC.normalize(s) or tostring(s):lower()
end

--- "appbar.search" -> "search".
function ScreenText.iconName(icon) return ((tostring(icon):match("[^%./]+$") or ""):gsub("_", " ")) end

--- Exact names first, then a name that begins so, then one that contains it. Buttons before other text; the front
-- window before the others. Two that fit equally well: nil and both, because pressing the wrong one is worse.
function ScreenText.named(list, name)
    name = key(name)
    if name == "" then return nil end
    local best, value, others
    for _i, e in ipairs(list) do
        local t = e.text and key(e.text) or e.icon and key(ScreenText.iconName(e.icon)) or ""
        if t ~= "" and e.kind ~= "book" and e.kind ~= "field" then
            local v = t == name and 3 or (" " .. t .. " "):find(" " .. name .. " ", 1, true) and (t:sub(1, #name) == name and 2 or 1) or 0
            if v > 0 then
                v = v * 100 + ((e.kind == "button" or e.kind == "icon") and 50 or 0) + (e.window or 0) / 100
                if not value or v > value then best, value, others = e, v, nil
                elseif v == value then others = others or { best } others[#others + 1] = e end
            end
        end
    end
    if others then return nil, others end
    return best
end

local function before(a, b)
    if a.y + a.h / 2 < b.y or b.y + b.h / 2 < a.y then return a.y < b.y end
    return a.x < b.x
end

function ScreenText.between(list, a, b)
    if b.y < a.y then a, b = b, a end
    local out = {}
    local window
    local start = ScreenText.under(list, a.x, a.y)
    window = start and start.window
    for _i, e in ipairs(list) do
        if e.text and e.text ~= "" and e.window == window and e.y + e.h > a.y and e.y <= b.y then
            local first, last = e.y <= a.y, e.y + e.h > b.y
            local r = e.button or e
            if not (first and r.x + r.w < a.x) and not (last and r.x > b.x) then out[#out + 1] = e end
        end
    end
    table.sort(out, before)
    return out
end

---------------------------------------------------------------- reading the windows

local found, window_number, owners -- while scanning

local function scope()
    local SubScreen = require("apps/kos/subscreen")
    local r = SubScreen.where and SubScreen.where()
    return r and r.x or 0, r and r.y or 0, r
end

local function add(e, x, y, w, h)
    local dx, dy, r = scope()
    e.x, e.y, e.w, e.h, e.dx, e.dy, e.window = x + dx, y + dy, w, h, dx, dy, window_number
    local left, top, right, bottom = 0, 0, found.w, found.h
    if r then left, top, right, bottom = r.x, r.y, r.x + r.w, r.y + r.h end
    if e.x >= right or e.y >= bottom or e.x + w <= left or e.y + h <= top or w <= 0 or h <= 0 then return end
    local owner = owners[#owners]
    if owner then
        e.owner = owner.widget
        local d = owner.widget.dimen
        -- a whole window that listens to taps is no button
        if e.kind == "text" and owner.press and d and d.h <= found.h / 5 then
            e.kind = "button"
            e.button = { x = d.x + dx, y = d.y + dy, w = d.w, h = d.h }
        end
    end
    found[#found + 1] = e
end

local function isPassword(w)
    -- an eye beside a field shows a password as plain text: it stays one
    return w.is_password_type or w.text_type == "password" or w._password_toggle ~= nil
end

local function fieldOf()
    for i = #owners, 1, -1 do
        local w = owners[i].widget
        if w.addChars and w.charlist then return w end
    end
end

-- The lines a TextBoxWidget shows now.
local function shownText(w)
    local lines = w.vertical_string_list
    if not lines or not w.charlist then return clean(w.text) end
    local from = w.height and w.virtual_line_num or 1
    local count = w.getVisLineCount and w:getVisLineCount() or #lines
    local first, last = lines[from], lines[math.min(#lines, from + count - 1)]
    if not first or not last then return clean(w.text) end
    local stop = last.end_offset
    if not stop then stop = last.offset and last.offset - 1 or #w.charlist end
    stop = math.min(#w.charlist, stop)
    if w._xtext then return clean(w._xtext:getText(first.offset, stop)) end
    return clean(table.concat(w.charlist, "", first.offset, stop))
end

local function pressable(w)
    if w.enabled == false then return false end
    if type(w.callback) == "function" or type(w.on_tap) == "function" then return true end
    for name in pairs(type(w.ges_events) == "table" and w.ges_events or {}) do
        if tostring(name):find("^Tap") and not tostring(name):find("^TapClose") then return true end
    end
    return false
end

-- Lines of the open book.
local function book(reader)
    local doc, view = reader.document, reader.view
    if not (doc and view) then return end
    local w, h = found.w, found.h
    local _dx, _dy, r = scope()
    if r then w, h = r.w, r.h end
    if reader.rolling then
        local all = doc:getTextFromPositions({ x = 0, y = 0 }, { x = w - 1, y = h - 1 }, true)
        for _i, b in ipairs(all and all.sboxes or {}) do
            local y = b.y + math.floor(b.h / 2)
            local line = doc:getTextFromPositions({ x = b.x + 1, y = y }, { x = b.x + b.w - 1, y = y }, true)
            if line and clean(line.text) ~= "" then add({ text = clean(line.text), kind = "book" }, b.x, b.y, b.w, b.h) end
        end
        return
    end
    local pages = {}
    if view.page_scroll then for _i, s in ipairs(view.page_states or {}) do pages[#pages + 1] = s.page end
    else pages[1] = view.state and view.state.page end
    for _i, page in ipairs(pages) do
        local ok, lines = pcall(doc.getPageTextBoxes or doc.getTextBoxes, doc, page)
        for _j, line in ipairs(ok and type(lines) == "table" and lines or {}) do
            local words, box = {}, nil
            for _k, word in ipairs(line) do
                if word.word and word.x0 then
                    words[#words + 1] = word.word
                    box = box and { math.min(box[1], word.x0), math.min(box[2], word.y0), math.max(box[3], word.x1), math.max(box[4], word.y1) }
                        or { word.x0, word.y0, word.x1, word.y1 }
                end
            end
            local rect = box and view:pageToScreenTransform(page, require("ui/geometry"):new{ x = box[1], y = box[2], w = box[3] - box[1], h = box[4] - box[2] })
            if rect then add({ text = clean(table.concat(words, " ")), kind = "book" }, rect.x, rect.y, rect.w, rect.h) end
        end
    end
end

-- Puts reading versions of paintTo in place, runs fn, and takes them out again whatever happens.
local function listening(fn)
    local TextWidget = require("ui/widget/textwidget")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local IconButton = require("ui/widget/iconbutton")
    local was = {}
    local function wrap(class, make)
        local own = rawget(class, "paintTo")
        was[#was + 1] = { class, own }
        class.paintTo = make(class.paintTo)
    end
    wrap(TextWidget, function(paint) return function(w, bb, x, y, ...)
        local size = w:getSize()
        if type(w.text) == "string" and clean(w.text) ~= "" then add({ text = clean(w.text), kind = "text", widget = w }, x, y, size.w, size.h) end
        return paint(w, bb, x, y, ...)
    end end)
    wrap(TextBoxWidget, function(paint) return function(w, bb, x, y, ...)
        local size = w:getSize()
        local field = fieldOf()
        if field and isPassword(field) then
            add({ kind = "field", password = true }, x, y, size.w, size.h)
        else
            local ok, text = pcall(shownText, w)
            add({ text = ok and text or clean(w.text), kind = field and "field" or "text", widget = w, field = field }, x, y, size.w, size.h)
        end
        return paint(w, bb, x, y, ...)
    end end)
    wrap(InputContainer, function(paint) return function(w, ...)
        owners[#owners + 1] = { widget = w, press = pressable(w) }
        paint(w, ...)
        owners[#owners] = nil
    end end)
    wrap(IconButton, function(paint) return function(w, bb, x, y, ...)
        paint(w, bb, x, y, ...)
        local d = w.dimen
        if d and w.icon and w.enabled ~= false then
            add({ kind = "icon", icon = w.icon }, d.x, d.y, d.w, d.h)
        end
    end end)
    local ok, err = xpcall(fn, debug.traceback)
    for i = #was, 1, -1 do was[i][1].paintTo = was[i][2] end
    if not ok then require("logger").warn("ScreenText:", err) end
end

local scratch
function ScreenText.scan()
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")
    local BB = require("ffi/blitbuffer")
    local w, h, kind = Screen.bb:getWidth(), Screen.bb:getHeight(), Screen.bb:getType()
    if scratch and (scratch:getWidth() ~= w or scratch:getHeight() ~= h or scratch:getType() ~= kind) then
        scratch:free()
        scratch = nil
    end
    scratch = scratch or BB.new(w, h, kind)
    found, owners = { w = w, h = h }, {}
    local stack = UIManager._window_stack
    local first = 1
    for i = #stack, 1, -1 do if stack[i].widget.covers_fullscreen then first = i break end end
    local SubScreen = require("apps/kos/subscreen")
    listening(function()
        local reader_paint
        local ok_r, ReaderUI = pcall(require, "apps/reader/readerui")
        local reader = ok_r and ReaderUI.instance
        if reader and reader.view then
            -- only when the book is painted at all: a window can hide it
            reader_paint = rawget(reader.view, "paintTo")
            local paint = reader.view.paintTo
            reader.view.paintTo = function(...)
                pcall(book, reader)
                return paint(...)
            end
        end
        local ok, err = xpcall(function()
            for i = first, #stack do
                local e = stack[i]
                if not e.widget.toast and not e.widget.invisible then
                    window_number = i
                    SubScreen.outside(e.widget.paintTo, e.widget, scratch, e.x, e.y)
                end
            end
        end, debug.traceback)
        if reader and reader.view then reader.view.paintTo = reader_paint end
        if not ok then error(err, 0) end
    end)
    local out = found
    found, owners = nil, nil
    return ScreenText.visible(out)
end

--- Pure: without what a later window or a later, larger thing covers completely.
function ScreenText.visible(list)
    local out = { w = list.w, h = list.h }
    for i, e in ipairs(list) do
        local hidden = false
        for j = i + 1, #list do
            local o = list[j]
            if o.window ~= e.window and o.x <= e.x and o.y <= e.y and o.x + o.w >= e.x + e.w and o.y + o.h >= e.y + e.h then hidden = true break end
        end
        if not hidden then out[#out + 1] = e end
    end
    return out
end

function ScreenText.free()
    if scratch then scratch:free() scratch = nil end
end

--- Pure: how many letters a text has.
function ScreenText.length(s)
    local n = 0
    for _c in tostring(s):gmatch(UTF8) do n = n + 1 end
    return n
end

return ScreenText
