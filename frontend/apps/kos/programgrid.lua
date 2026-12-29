--[[--
UniOS's programs in fixed groups, drawn into any rectangle: Home (windesktop.lua) and every empty place use this list.

Each program has one place: its group, always in the same order. The pinned ones stand first as well. When everything
fits on one page the icons grow until the page is full; otherwise it is several pages, with the names of the groups
in the last row, where the thumb is: tap one to go there.

    Grid.groups(apps, pins)                 pure: { { title, apps }, … }, without empty groups
    Grid.pages(groups, w, h, m)             pure: what stands where
    Grid.paint(p, x, y, w, h, state, on)    p = a painter of winstyle.lua; state = { page, pages }, kept by the caller;
                                            on = { open(app), hold(app), refresh() }
    Grid.turn(state, by)                    true if there was such a page
]]

local Grid = {
    CELL = 68, -- the least width of a column, in dp; the switches on Home stand in the same columns
}

--- Which group a program belongs to, in the order in which they are shown. Programs that are in no list:
-- pages and programs of the user's own (tap_only) are under Explore, the rest under System.
Grid.GROUPS = {
    { title = "Read", "continue", "files", "history", "favorites", "collections", "search", "dictionary", "wikipedia",
      "latexview", "sheets", "jsonview", "viewer3d", "gdrive", "readingcomfort" },
    { title = "Talk", "alm", "gemma", "assistant", "voicewave", "voicenotes", "livestate", "pointspeak", "telegram",
      "audio", "colabai", "models" },
    { title = "Make", "texteditor", "qtodo", "focus", "reminders", "canvas", "music", "djai", "icons", "studio", "terminal",
      "formulas", "latexsymbols", "characters", "alphabet", "qrclipboard", "snapshot", "versions" },
    { title = "Explore", other_pages = true, "experiments", "pendulums", "bodies", "dice", "lightlab", "dioderectifier",
      "entropy", "phase", "voxelroom", "gaze", "frames" },
    { title = "System", other = true, "settings", "quicktoggles", "windows", "tasks", "modules", "masterrecord", "updates", "themes",
      "lockscreen", "keyboardlayout", "thumbinput", "laptop", "connect", "share" },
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

--- Pure: the groups one below the other on pages of w x h. m = { cell_w, cell_h, head, gap }.
-- A group goes on over the page where the room ends, so that only the last page can have some left. Returns the pages, each a list of
-- { group = number, y, first, last }, and the number of columns.
function Grid.pages(groups, w, h, m)
    local cols = math.max(1, math.floor(w / m.cell_w))
    local whole = math.max(1, math.floor((h - m.head) / m.cell_h)) -- rows on an empty page
    local pages, y = { {} }, 0
    for i, group in ipairs(groups) do
        local at = 1
        while at <= #group.apps do
            local need = math.ceil((#group.apps - at + 1) / cols)
            local rows = math.floor((h - y - m.head) / m.cell_h)
            if y > 0 and rows < 1 then
                pages[#pages + 1], y, rows = {}, 0, whole
            end
            rows = math.min(need, math.max(1, rows))
            local last = math.min(#group.apps, at + rows * cols - 1)
            table.insert(pages[#pages], { group = i, y = y, first = at, last = last })
            y = y + m.head + rows * m.cell_h + m.gap
            at = last + 1
        end
    end
    return pages, cols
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
    local groups = Grid.groups(state.apps or Style.apps(), Style.pins("kos_win_desktop"))
    local name, heading = { size = 12, align = "center" }, { size = 13, bold = true }
    local line = p:lineHeight(name)
    local m, pages, cols
    local function try(part, room)
        m = { cell_w = dp(Grid.CELL * part), head = dp(26), gap = dp(6), icon = dp(38 * part) }
        m.cell_h = dp(6) + m.icon + dp(4) + 2 * line + dp(4)
        pages, cols = Grid.pages(groups, w, room, m)
        return #pages == 1
    end
    local index_h = 0
    for part = 160, 100, -5 do -- as large as fits on one page
        if try(part / 100, h) then break end
    end
    if #pages > 1 then
        index_h = dp(36)
        try(1, h - index_h)
    end
    state.pages = #pages
    state.page = math.max(1, math.min(state.page or 1, #pages))
    -- what is left over goes between the rows, so that no page ends in an empty strip
    local page = pages[state.page]
    local rows = 0
    for _i, part in ipairs(page) do rows = rows + math.ceil((part.last - part.first + 1) / cols) end
    local bottom = page[#page].y + m.head + math.ceil((page[#page].last - page[#page].first + 1) / cols) * m.cell_h
    local more = math.max(0, math.min(dp(18), math.floor((h - index_h - bottom) / rows)))
    local cell_w = math.floor(w / cols)
    local above = 0 -- rows that got more room
    for _i, part in ipairs(page) do
        local top = y + part.y + above * more
        above = above + math.ceil((part.last - part.first + 1) / cols)
        p:text(_(groups[part.group].title), x + dp(4), top, w - dp(8), c.text2, { size = heading.size, bold = true, middle = m.head })
        local left = #groups[part.group].apps - part.last
        if left > 0 then -- the group goes on on the next page
            p:text("+" .. left, x, top, w - dp(8), c.accent, { size = heading.size, align = "right", middle = m.head })
            p:hit(x + w - dp(60), top - dp(6), dp(60), m.head + dp(8), function()
                Grid.turn(state, 1)
                on.refresh()
            end)
        end
        for i = part.first, part.last do
            local app = groups[part.group].apps[i]
            local cx = x + (i - part.first) % cols * cell_w
            local cy = top + m.head + math.floor((i - part.first) / cols) * (m.cell_h + more)
            local ix, iy = cx + math.floor((cell_w - m.icon) / 2), cy + dp(6)
            p:app(app, ix, iy, m.icon)
            p:name(app.title, cx + dp(2), iy + m.icon + dp(4), cell_w - dp(4), c.text, name)
            p:hit(cx, cy, cell_w, m.cell_h, function() on.open(app) end, function() on.hold(app) end).app = app
            p:hit(ix, iy, m.icon, m.icon, function() on.open(app) end, function() -- hold the picture itself: change it
                require("apps/kos/appicons").editApp(app, function() on.hold(app) end)
            end)
        end
    end
    if #pages == 1 then return end
    -- the names of the groups: where one is, and the way to the others
    local here, first = {}, {}
    for n, parts in ipairs(pages) do for _i, part in ipairs(parts) do
        first[part.group] = first[part.group] or n
        if n == state.page then here[part.group] = true end
    end end
    local iw, iy = math.floor(w / #groups), y + h - index_h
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
