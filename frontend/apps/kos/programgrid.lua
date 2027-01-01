-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS's programs in fixed groups, drawn into any rectangle: Home (windesktop.lua) and every empty place use this list.

The page fills from the lower end up, beginning on the side of the hand (apps/kos/ui/focus.lua): the pinned programs, the
most used one first, then the groups, each always in the same order. When everything fits on one page the icons grow;
otherwise it is several pages, with the names of the groups in the first row: tap one to go there.

    Grid.groups(apps, pins)                 pure: { { title, apps }, … }, without empty groups
    Grid.pages(groups, w, h, m)             pure: what stands where
    Grid.paint(p, x, y, w, h, state, on)    p = a painter of winstyle.lua; state = { page, pages }, kept by the caller;
                                            on = { open(app), hold(app), refresh() };
                                            state.taken(x, y, w, h) = true where something else stands already
    Grid.turn(state, by)                    true if there was such a page
]]

local Grid = {
}

--- Which group a program belongs to, in the order in which they are shown. Programs that are in no list:
-- pages and programs of the user's own (tap_only) are under Explore, the rest under System.
Grid.GROUPS = {
    { title = "Read", "continue", "files", "docs", "book", "history", "favorites", "collections", "search", "dictionary", "wikipedia",
      "latexview", "sheets", "jsonview", "viewer3d", "gdrive", "readingcomfort" },
    { title = "Talk", "alm", "gemma", "assistant", "voicewave", "voicenotes", "livestate", "pointspeak", "telegram",
      "audio", "colabai", "models" },
    { title = "Make", "texteditor", "qtodo", "focus", "reminders", "canvas", "music", "djai", "icons", "studio", "terminal",
      "formulas", "latexsymbols", "characters", "alphabet", "handwriting", "qrclipboard", "snapshot", "versions" },
    { title = "Explore", other_pages = true, "experiments", "animator", "pendulums", "bodies", "dice", "lightlab", "dioderectifier",
      "energy", "entropy", "phase", "voxelroom", "gaze", "frames" },
    { title = "System", other = true, "settings", "quicktoggles", "windows", "corridor", "wall", "tasks", "modules", "truth", "masterrecord", "updates", "themes", "size", "plainlist",
      "lockscreen", "keyboardlayout", "thumbinput", "laptop", "connect", "cluster", "hostwindows", "share" },
}

--- Pure: the programs in their groups. pins = ids shown first, under "Pinned".
function Grid.groups(apps, pins)
    local by, placed, out = {}, {}, {}
    for _i, app in ipairs(apps) do by[app.id] = by[app.id] or app end
    local function add(title, list)
        if #list > 0 then out[#out + 1] = { title = title, apps = list } end
    end
    local pinned = {}
    for _i, id in ipairs(pins or {}) do pinned[#pinned + 1] = by[id] end
    add("Pinned", pinned)
    for _i, group in ipairs(Grid.GROUPS) do for _j, id in ipairs(group) do placed[id] = true end end
    for _i, group in ipairs(Grid.GROUPS) do
        local list = {}
        for _j, id in ipairs(group) do list[#list + 1] = by[id] end
        for _j, app in ipairs(apps) do
            if not placed[app.id] and (app.tap_only and group.other_pages or not app.tap_only and group.other) then
                placed[app.id] = true
                list[#list + 1] = app
            end
        end
        add(group.title, list)
    end
    return out
end

--- Pure: the groups on pages of w x h, from the lower end up and from the hand's side on, so that the first program lies
-- nearest to the thumb. m = { cell_w, cell_h, head, gap, side = "right"|"left"|"both", taken = fn(x, y, w, h) or nil }.
-- The name of a group stands above its rows. A group goes on over the page where the room ends, so that only the last page
-- can have some left. Returns the pages, each a list of { group = number, y (of the name), x, w (its row), first, last,
-- cells = { { x, y }, … } }, and the number of columns.
function Grid.pages(groups, w, h, m)
    local cols = math.max(1, math.floor(w / m.cell_w))
    local cell_w = math.floor(w / cols)
    local order = {}
    for i = 1, cols do
        local near = m.side == "both" and (i % 2 == 1 and cols - (i - 1) / 2 or i / 2) or m.side == "left" and i or cols + 1 - i
        order[i] = (near - 1) * cell_w
    end
    local pages, floor, taken = { {} }, h, m.taken
    local function free(y)
        local out = {}
        for _i, x in ipairs(order) do
            if not (taken and taken(x, y, cell_w, m.cell_h)) then out[#out + 1] = x end
        end
        return out
    end
    for i, group in ipairs(groups) do
        local at = 1
        while at <= #group.apps do
            local part = { group = i, first = at, cells = {} }
            while at <= #group.apps do
                local y = floor - m.cell_h
                if y < m.head and not (floor == h and #pages[#pages] == 0 and #part.cells == 0) then break end
                local row = free(y)
                for _i, x in ipairs(row) do
                    if at > #group.apps then break end
                    part.cells[#part.cells + 1] = { x = x, y = y }
                    part.x, part.right = math.min(part.row == y and part.x or w, x), math.max(part.row == y and part.right or 0, x + cell_w)
                    part.row = y
                    at = at + 1
                end
                floor = y
            end
            if #part.cells > 0 then
                part.y, part.w, part.last = part.row - m.head, part.right - part.x, at - 1
                floor = part.y - m.gap
                table.insert(pages[#pages], part)
            elseif #pages[#pages] == 0 then
                taken = nil -- no program would ever fit beside what stands there
            end
            if at <= #group.apps then pages[#pages + 1], floor = {}, h end
        end
    end
    return pages, cols
end

--- Pure: the part of a heading's row that nothing else stands on: from the hand's end the first free columns side by side.
-- taken(x) says whether the column at x is. Returns x and width; all of it when no column is free.
function Grid.free(x, w, cell_w, side, taken)
    local n, from, to = math.floor(w / cell_w), nil, nil
    for i = 0, n - 1 do
        local cx = side == "left" and x + i * cell_w or x + w - (i + 1) * cell_w
        if not (taken and taken(cx)) then
            from, to = from and math.min(from, cx) or cx, math.max(to or cx, cx)
        elseif from then break end
    end
    if not from then return x, w end
    return from, to - from + cell_w
end

function Grid.turn(state, by)
    local page = math.max(1, math.min(state.pages or 1, (state.page or 1) + by))
    if page == state.page then return false end
    state.page = page
    return true
end

function Grid.paint(p, x, y, w, h, state, on)
    local _ = require("gettext")
    local Style = require("apps/kos/winstyle")
    local dp, c = Style.dp, p.c
    local groups = Grid.groups(state.apps or Style.apps(), require("apps/kos/ui/focus").order("programs", Style.pins("kos_win_desktop")))
    local name, heading = { size = 12, align = "center" }, { size = 13, bold = true }
    local q, pad = Style.q, Style.pad()
    -- whole columns, on the lines of the grid (ui/grid.lua): what is left over lies beside them, at the right end
    local whole, inset = nil, Style.inset()
    -- (their cells hold the inset already, so they may begin where the margin of a page does)
    local line = require("apps/kos/ui/grid").near(p.x + x) - p.x
    local room = x + w - line + inset
    whole = math.max(1, math.floor(room / q(2))) * q(2)
    if whole <= room then x, w = line, whole end
    local top = require("apps/kos/ui/grid").near(p.y + y) - p.y -- and whole rows
    h = require("apps/kos/ui/grid").down(y + h - top + 1)
    y = top
    local m, pages, cols
    local side = state.side or require("apps/kos/ui/focus").hand()
    local function try(n, room) -- a program is n x n quanta
        m = { cell_w = q(n), cell_h = q(n), head = q(1), gap = 0, icon = q(n - 1) - pad, side = side }
        m.taken = state.taken and function(cx, cy, cw, ch) return state.taken(x + cx, y + cy, cw, ch) end
        pages, cols = Grid.pages(groups, w, room, m)
        return #pages == 1
    end
    local index_h = 0
    for n = 3, 2, -1 do -- as large as fits on one page
        if try(n, h) then break end
    end
    if #pages > 1 and h >= q(4) then -- in a lower room a swipe turns the pages
        index_h = q(1)
        y = y + index_h -- the names of the groups stand at the upper end: the lower one is for what is pressed
        try(2, h - index_h)
    end
    state.pages = #pages
    state.page = math.max(1, math.min(state.page or 1, #pages))
    local cell_w = math.floor(w / cols)
    for _i, part in ipairs(pages[state.page]) do
        local group = groups[part.group]
        local align = side == "left" and "left" or "right"
        local named = part.y >= 0 -- a very low room has none for the name
        local hx, hw = Grid.free(part.x, part.w, cell_w, side, m.taken and function(cx) return m.taken(cx, part.y, cell_w, m.head) end)
        if named then p:text(_(group.title), x + hx + inset, y + part.y, hw - 2 * inset, c.text2, { size = heading.size, bold = true, align = align, middle = m.head }) end
        local left = #group.apps - part.last
        if named and left > 0 and hw >= 2 * cell_w then -- the group goes on on the next page
            p:text("+" .. left, x + hx + inset, y + part.y, hw - 2 * inset, c.accent, { size = heading.size, align = align == "left" and "right" or "left", middle = m.head })
            p:hit(x + (align == "left" and hx + hw - dp(60) or hx), y + part.y, dp(60), m.head, function()
                Grid.turn(state, 1)
                on.refresh()
            end)
        end
        for i = part.first, part.last do
            local app = group.apps[i]
            local cell = part.cells[i - part.first + 1]
            local cx, cy = x + cell.x, y + cell.y
            local ix, iy = cx + math.floor((cell_w - m.icon) / 2), cy + pad
            p:app(app, ix, iy, m.icon)
            p:name(app.title, cx + dp(4), iy + m.icon + dp(1), cell_w - dp(8), c.text, name)
            p:hit(cx, cy, cell_w, m.cell_h, function() on.open(app) end, function() on.hold(app) end).app = app
            p:hit(ix, iy, m.icon, m.icon, function() on.open(app) end, function() -- hold the picture itself: change it
                require("apps/kos/appicons").editApp(app, function() on.hold(app) end)
            end)
        end
    end
    if index_h == 0 then return end
    -- the names of the groups: where one is, and the way to the others
    local here, first = {}, {}
    for n, parts in ipairs(pages) do for _i, part in ipairs(parts) do
        first[part.group] = first[part.group] or n
        if n == state.page then here[part.group] = true end
    end end
    local iw, iy = require("apps/kos/ui/grid").down(w / #groups), y - index_h
    if iw == 0 then iw = Style.whole(w / #groups) end
    local size = 13
    for _i, group in ipairs(groups) do -- one size for all of them
        while size > 9 and p:measure(_(group.title), { size = size, bold = true }) > iw - dp(4) do size = size - 1 end
    end
    for i, group in ipairs(groups) do
        local ix = x + (i - 1) * iw
        p:text(_(group.title), ix + dp(2), iy, iw - dp(4), here[i] and c.text or c.text2, { size = size, bold = here[i], align = "center", middle = index_h - dp(6) })
        if here[i] then
            local mark = math.min(dp(16), iw - dp(4))
            p:round(ix + math.floor((iw - mark) / 2), iy + index_h - dp(7), mark, dp(3), dp(1), c.accent)
        end
        p:hit(ix, iy, iw, index_h, function()
            state.page = first[i]
            on.refresh()
        end)
    end
end

return Grid
