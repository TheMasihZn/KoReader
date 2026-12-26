--[[--
The icon window: hold any icon of UniOS and it opens for that icon.

It is the Holy Cart suit window (github.com/TheMasihZn/HolyCart, suits/): 302 symbols, each made by a formula, with
their family and formula shown, a colour and a preview. Here it also has a tile, a button that puts the symbol on
the app or menu line, one that goes back to the standard icon, and one that opens it on the drawing sheet of the
Icons app to change its lines by hand.

    IconEditor.open{ name = "kos.app.files", title = "Files", about = "Opens: …", menu = function() … end }
        name    what the icon is saved as (see apps/kos/appicons.lua)
        menu    optional: opens the app's own menu (pin, open…)
]]

local AppIcons = require("apps/kos/appicons")
local Style = require("apps/kos/winstyle")

local IconEditor = {}

local COLOURS = { "#000000", "#c8102e", "#1f4fbf", "#1d8a3a", "#b8860b", "#5b35a5", "#6b6b6b" } -- black, then Holy Cart's presets
local TILES = { "black", "white", "none" }

--- Pure: numbers of the suits in a family (nil = all) whose name, number, family or formula has the text.
function IconEditor.filter(suits, family, query)
    local out = {}
    query = query and query:lower() or ""
    for i, s in ipairs(suits) do
        if (not family or s.family:match("^[^+]*") == family)
            and (query == "" or (s.id .. " " .. s.name .. " " .. s.family .. " " .. s.formula):lower():find(query, 1, true)) then
            out[#out + 1] = i
        end
    end
    return out
end

--- Pure: names of the families in the order they first appear.
function IconEditor.families(suits)
    local out, had = {}, {}
    for _, s in ipairs(suits) do
        local f = s.family:match("^[^+]*")
        if not had[f] then had[f] = true; out[#out + 1] = f end
    end
    return out
end

local function hexRGB(hex)
    return { tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16) }
end

local function drawPanel(state, window, w, h)
    local UIManager = require("ui/uimanager")
    local _ = require("gettext")
    local T = require("ffi/util").template
    local dp = Style.dp
    local suits = AppIcons.suits()
    local Panel = Style.panel():extend{}

    local function redraw() window:refresh() end
    local function turn(by)
        state.page = math.max(1, math.min(state.pages or 1, state.page + by))
        redraw()
    end
    local function refilter()
        state.shown = IconEditor.filter(suits, state.family, state.query)
        state.page = 1
        redraw()
    end
    local function chooseFamily()
        local rows, row, dialog = {}, {}, nil
        local function add(text, value)
            row[#row + 1] = { text = text, callback = function()
                UIManager:close(dialog)
                state.family = value
                refilter()
            end }
            if #row == 3 then rows[#rows + 1] = row; row = {} end
        end
        add(_("All"), nil)
        for _i, f in ipairs(IconEditor.families(suits)) do add(f, f) end
        if #row > 0 then rows[#rows + 1] = row end
        dialog = require("ui/widget/buttondialog"):new{ title = _("Family"), buttons = rows, rows_per_page = 8 }
        UIManager:show(dialog)
    end
    local function search()
        local dialog
        dialog = require("ui/widget/inputdialog"):new{
            title = _("Search name or formula"), input = state.query or "",
            buttons = {{
                { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
                { text = _("Search"), is_enter_default = true, callback = function()
                    state.query = dialog:getInputText()
                    UIManager:close(dialog)
                    refilter()
                end },
            }},
        }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end
    local function look() return { tile = state.tile, color = state.color } end

    function Panel:onPanelSwipe(_arg, ges)
        if ges.direction == "west" or ges.direction == "north" then turn(1)
        elseif ges.direction == "east" or ges.direction == "south" then turn(-1) end
        return true
    end

    function Panel:draw(p)
        local c = p.c
        local pad = dp(12)
        local inner = w - 2 * pad
        p:rect(0, 0, w, h, c.card)
        local picked = state.pick and suits[state.pick]

        -- what is being changed: its icon now, or the picked symbol
        local big = dp(64)
        local file = picked and AppIcons.suitFile(state.pick, look()) or AppIcons.userFile(state.name) or state.now or AppIcons.file(state.name, state.text)
        if file then Style.paintIcon(p.bb, file, p.x + pad, p.y + pad, big, AppIcons.isColoured(file)) end
        local tx, tw = pad + big + dp(12), inner - big - dp(12)
        p:text(state.title, tx, pad, tw, c.text, { size = 18, bold = true })
        p:text(state.about, tx, pad + dp(26), tw, c.text2, { size = 13 })
        p:text(picked and T(_("%1 · %2"), picked.name, picked.formula) or _("Tap a symbol below to use it as the icon."),
            tx, pad + dp(43), tw, c.text2, { size = 13 })
        -- its place in the font of all icons (apps/kos/iconfont.lua): a tap copies the character
        local IconFont = require("apps/kos/iconfont")
        local letter = picked and "symbol." .. picked.id or IconFont.nameOf(state.name)
        if not IconFont.find(letter) and state.now then letter = IconFont.nameOf(state.now) end
        if IconFont.find(letter) then
            p:text(T(_("Character %1, tap to copy"), IconFont.address(letter)), tx, pad + dp(60), tw, c.accent, { size = 13 })
            p:hit(tx, pad + dp(56), tw, dp(28), function()
                require("device").input.setClipboardText(IconFont.char(letter))
                UIManager:show(require("ui/widget/notification"):new{ text = T(_("Copied: %1"), IconFont.char(letter)) })
            end)
        end

        local function button(text, x, y, bw, fn, on, enabled)
            local bh = dp(36)
            p:card(x, y, bw, bh, dp(4), on and c.accent or c.button, on and c.accent or c.stroke)
            p:text(text, x + dp(4), y, bw - dp(8), on and (Style.dark() and { 0, 0, 0 } or { 255, 255, 255 }) or enabled == false and c.pill or c.text,
                { size = 14, align = "center", middle = bh })
            if enabled ~= false then p:hit(x, y, bw, bh, fn) end
        end

        -- tile and colour
        local gap = dp(6)
        local y = pad + dp(88)
        local names = { black = _("Dark tile"), white = _("White tile"), none = _("No tile") }
        local bw = math.floor((inner - 2 * gap) / 3)
        for i, tile in ipairs(TILES) do
            button(names[tile], pad + (i - 1) * (bw + gap), y, bw, function() state.tile = tile; redraw() end, state.tile == tile)
        end
        y = y + dp(36) + gap
        local dot = math.min(dp(30), math.floor(inner / #COLOURS) - gap)
        for i, hex in ipairs(COLOURS) do
            local x = pad + (i - 1) * math.floor(inner / #COLOURS)
            if state.color == hex then p:round(x - dp(3), y - dp(3), dot + dp(6), dot + dp(6), math.floor(dot / 2) + dp(3), c.accent) end
            p:round(x, y, dot, dot, math.floor(dot / 2), hexRGB(hex))
            p:hit(x - dp(4), y - dp(4), dot + dp(10), dot + dp(8), function() state.color = hex; redraw() end)
        end
        y = y + dot + gap + dp(4)

        -- which symbols
        bw = math.floor((inner - gap) / 2)
        button(T(_("Family: %1"), state.family or _("all")), pad, y, bw, chooseFamily)
        button((state.query or "") ~= "" and T(_("Search: %1"), state.query) or _("Search"), pad + bw + gap, y, bw, search)
        y = y + dp(36) + gap

        -- the buttons at the bottom, two rows
        local by = h - pad - 2 * dp(36) - gap
        button(_("Use this icon"), pad, by, bw, function()
            local svg = AppIcons.suitSVG(suits[state.pick], look())
            if AppIcons.save(state.name, svg) then
                window:close(true)
            else
                UIManager:show(require("ui/widget/infomessage"):new{ text = _("Could not save the icon."), icon = "notice-warning" })
            end
        end, picked ~= nil, picked ~= nil)
        button(_("Standard icon"), pad + bw + gap, by, bw, function()
            state.pick = nil
            AppIcons.reset(state.name)
            redraw()
        end, false, AppIcons.userFile(state.name) ~= nil)
        by = by + dp(36) + gap
        local third = state.menu and math.floor((inner - gap) / 2) or inner
        button(_("Draw it by hand"), pad, by, third, function()
            local icons = require("pluginloader"):getPluginInstance("icons")
            if not icons then return end
            window:close(true)
            icons:editIcon(state.name, picked)
        end)
        if state.menu then
            button(_("Open, pin, more…"), pad + third + gap, by, third, function() window:close(true); state.menu() end)
        end

        -- symbols
        local nav = dp(30)
        local room = h - pad - 2 * dp(36) - 2 * gap - nav - y
        local cell = dp(58)
        local cols = math.max(1, math.floor(inner / cell))
        local rows = math.max(1, math.floor(room / cell))
        local cw = math.floor(inner / cols)
        state.pages = math.max(1, math.ceil(#state.shown / (cols * rows)))
        state.page = math.min(state.page, state.pages)
        local size = dp(42)
        for i = 1, cols * rows do
            local n = state.shown[(state.page - 1) * cols * rows + i]
            if not n then break end
            local x, cy = pad + (i - 1) % cols * cw, y + math.floor((i - 1) / cols) * cell
            if n == state.pick then p:card(x + dp(1), cy + dp(1), cw - dp(2), cell - dp(2), dp(6), c.field, c.accent) end
            local f = AppIcons.suitFile(n)
            if f then Style.paintIcon(p.bb, f, p.x + x + math.floor((cw - size) / 2), p.y + cy + math.floor((cell - size) / 2), size) end
            p:hit(x, cy, cw, cell, function() state.pick = n; redraw() end, function()
                UIManager:show(require("ui/widget/infomessage"):new{
                    text = suits[n].id .. ": " .. suits[n].name .. "\n" .. _("Formula") .. ": " .. suits[n].formula .. "\n" .. _("Parameters") .. ": " .. suits[n].params,
                })
            end)
        end
        local ny = y + rows * cell
        p:text(#state.shown == 0 and _("Nothing found") or T(_("%1 of %2"), state.page, state.pages), pad, ny, inner, c.text2, { size = 13, align = "center", middle = nav })
        local ic = dp(18)
        if state.page > 1 then
            p:icon("left", pad + dp(30), ny + math.floor((nav - ic) / 2), ic)
            p:hit(pad, ny, dp(90), nav, function() turn(-1) end)
        end
        if state.page < state.pages then
            p:icon("right", w - pad - dp(30) - ic, ny + math.floor((nav - ic) / 2), ic)
            p:hit(w - pad - dp(90), ny, dp(90), nav, function() turn(1) end)
        end
    end

    return Panel:new{ width = w, height = h }
end

function IconEditor.open(opts)
    local _ = require("gettext")
    local suits = AppIcons.suits()
    local state = {
        name = opts.name, title = opts.title, about = opts.about or "", text = opts.text, now = opts.now, menu = opts.menu,
        tile = opts.tile or "black", color = COLOURS[1], page = 1, shown = IconEditor.filter(suits),
    }
    local Windows = require("apps/kos/windows")
    for _i, a in ipairs(Style.apps()) do if a.id == "icons" then Windows.launching_app = a end end
    local window = require("apps/kos/appwindow"):open{
        title = _("Icon"),
        max_content_dp = 560,
        build = function(window, w, h) return drawPanel(state, window, w, h) end,
        on_close = AppIcons.freeSuits,
    }
    Windows.launching_app = nil
    window._leaving_for_home = true -- closing it goes back to where the icon was held, not to Home
    return window
end

return IconEditor
