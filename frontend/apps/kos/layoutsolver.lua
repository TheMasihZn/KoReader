--[[--
Layout solver: the geometry ring of the window manager. A pure function, no UI and no state:

    Layout = LayoutSolver.solve(Screen, Windows, Rules)

so the same input always gives the same picture (stateless OS rule), and an AI can rewrite the
behaviour by editing Rules (a plain table, also loadable from Q/settings/windowRules.lua) without
touching code.

Guarantee (the mask rule): every pixel of the screen belongs to exactly one rect of the result,
either a window or a named filler. Nothing is "white and unaccounted for": fillers are painted with
the theme's background, so a window smaller than its cell (fixed aspect ratio, keyboard, fold,
split) never shows a flash.

Screen  = { w, h, insets = { top, bottom, left, right }, keyboard = px, posture = "open"|"folded"|"external" }
Windows = { { id, kind, focused, aspect = w/h or nil, min_w, min_h, share = 1/3 ... }, ... } (order = screen order)
Result  = { windows = { [id] = { x, y, w, h } }, hidden = { id, ... }, fillers = { { name, x, y, w, h } }, mode }
]]

local LayoutSolver = {}

--- Defaults; every value can be overridden by Rules.
LayoutSolver.RULES = {
    -- usable area wider than this ratio (w/h) is split into columns, otherwise into rows
    columns_above_ratio = 1.0,
    -- default share of the first window when two are shown (Masih: 1/3 assistant, 2/3 app)
    two_window_shares = { 1 / 3, 2 / 3 },
    -- smallest a window may get, in px, per kind; "default" for any kind not listed
    min_size = { default = { w = 320, h = 240 }, keyboard = { w = 0, h = 0 } },
    -- more windows than fit: show the focused one (and as many others as fit), the rest go to the switcher
    overflow = "focus_first",
    -- the keyboard area is a filler that the keyboard widget paints over, never shared with a window
    keyboard_is_filler = true,
}

local function merge(base, over)
    if type(over) ~= "table" then return base end
    local out = {}
    for k, v in pairs(base) do out[k] = v end
    for k, v in pairs(over) do
        if type(v) == "table" and type(base[k]) == "table" then out[k] = merge(base[k], v) else out[k] = v end
    end
    return out
end

local function rect(x, y, w, h) return { x = x, y = y, w = math.max(0, w), h = math.max(0, h) } end

local function minFor(rules, win)
    local m = rules.min_size[win.kind or "default"] or rules.min_size.default
    return win.min_w or m.w, win.min_h or m.h
end

--- Fits a window with a fixed aspect ratio inside a cell; returns its rect and the leftover strips.
local function fit(cell, aspect)
    if not aspect or aspect <= 0 or cell.w == 0 or cell.h == 0 then return cell, {} end
    local w, h = cell.w, math.floor(cell.w / aspect + 0.5)
    if h > cell.h then h = cell.h; w = math.floor(cell.h * aspect + 0.5) end
    local x = cell.x + math.floor((cell.w - w) / 2)
    local y = cell.y + math.floor((cell.h - h) / 2)
    local left = {}
    if y > cell.y then left[#left + 1] = rect(cell.x, cell.y, cell.w, y - cell.y) end
    if y + h < cell.y + cell.h then left[#left + 1] = rect(cell.x, y + h, cell.w, cell.y + cell.h - y - h) end
    if x > cell.x then left[#left + 1] = rect(cell.x, y, x - cell.x, h) end
    if x + w < cell.x + cell.w then left[#left + 1] = rect(x + w, y, cell.x + cell.w - x - w, h) end
    return rect(x, y, w, h), left
end

--- Splits a length into parts by shares, integers only, last part takes the remainder (no lost pixel).
local function cut(len, shares)
    local total = 0
    for _, s in ipairs(shares) do total = total + s end
    local out, used = {}, 0
    for i, s in ipairs(shares) do
        local n = (i == #shares) and (len - used) or math.floor(len * s / total + 0.5)
        out[i] = n
        used = used + n
    end
    return out
end

function LayoutSolver.solve(screen, windows, rules)
    rules = merge(LayoutSolver.RULES, rules)
    local ins = screen.insets or {}
    local top, bottom = ins.top or 0, ins.bottom or 0
    local left, right = ins.left or 0, ins.right or 0
    local kb = math.max(0, screen.keyboard or 0)
    local result = { windows = {}, hidden = {}, fillers = {}, mode = "empty" }
    local function filler(name, r) if r.w > 0 and r.h > 0 then r.name = name; table.insert(result.fillers, r) end end

    -- system bars and the keyboard are fillers: accounted for, painted, never under a window
    filler("inset_top", rect(0, 0, screen.w, top))
    filler("inset_left", rect(0, top, left, screen.h - top - bottom - kb))
    filler("inset_right", rect(screen.w - right, top, right, screen.h - top - bottom - kb))
    filler("keyboard", rect(0, screen.h - bottom - kb, screen.w, kb))
    filler("inset_bottom", rect(0, screen.h - bottom, screen.w, bottom))
    local usable = rect(left, top, screen.w - left - right, screen.h - top - bottom - kb)

    -- choose what is visible: focused first, then in order, while minimum sizes fit
    local columns = usable.h == 0 or (usable.w / math.max(1, usable.h)) > rules.columns_above_ratio
    local order = {}
    for _, w in ipairs(windows) do if w.focused then order[#order + 1] = w end end
    for _, w in ipairs(windows) do if not w.focused then order[#order + 1] = w end end
    local shown, need = {}, 0
    for _, w in ipairs(order) do
        local mw, mh = minFor(rules, w)
        local add = columns and mw or mh
        local room = columns and usable.w or usable.h
        if #shown == 0 or need + add <= room then
            shown[#shown + 1] = w
            need = need + add
        else
            table.insert(result.hidden, w.id)
        end
    end
    -- keep screen order among the shown ones
    local pos = {}
    for i, w in ipairs(windows) do pos[w.id] = i end
    table.sort(shown, function(a, b) return pos[a.id] < pos[b.id] end)

    if #shown == 0 then filler("background", usable); return result end
    result.mode = #shown == 1 and "single" or (columns and "columns" or "rows")

    local shares = {}
    for i, w in ipairs(shown) do
        shares[i] = w.share or (#shown == 2 and rules.two_window_shares[i]) or (1 / #shown)
    end
    local sizes = cut(columns and usable.w or usable.h, shares)
    local offset = columns and usable.x or usable.y
    for i, w in ipairs(shown) do
        local cell = columns and rect(offset, usable.y, sizes[i], usable.h)
            or rect(usable.x, offset, usable.w, sizes[i])
        offset = offset + sizes[i]
        local r, rest = fit(cell, w.aspect)
        result.windows[w.id] = r
        for _, f in ipairs(rest) do filler("letterbox:" .. tostring(w.id), f) end
    end
    return result
end

--- Checks the mask rule: every pixel covered exactly once. Returns true or false, reason.
function LayoutSolver.check(screen, result)
    local rects = {}
    for _, r in pairs(result.windows) do rects[#rects + 1] = r end
    for _, r in ipairs(result.fillers) do rects[#rects + 1] = r end
    local area = 0
    for i, a in ipairs(rects) do
        if a.x < 0 or a.y < 0 or a.x + a.w > screen.w or a.y + a.h > screen.h then return false, "outside" end
        area = area + a.w * a.h
        for j = i + 1, #rects do
            local b = rects[j]
            if a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
                and a.w > 0 and a.h > 0 and b.w > 0 and b.h > 0 then return false, "overlap" end
        end
    end
    if area ~= screen.w * screen.h then return false, ("covered %d of %d px"):format(area, screen.w * screen.h) end
    return true
end

--- Rules from Q/settings/windowRules.lua (a Lua table), merged over the defaults. The AI edits that file.
function LayoutSolver.loadRules(path)
    local f = path and io.open(path, "r")
    if not f then return LayoutSolver.RULES end
    local src = f:read("*a"); f:close()
    local chunk = load and load("return " .. src:gsub("^%s*return%s+", ""), "windowRules", "t", {})
    local ok, t = pcall(chunk or function() end)
    return (ok and type(t) == "table") and merge(LayoutSolver.RULES, t) or LayoutSolver.RULES
end

return LayoutSolver
