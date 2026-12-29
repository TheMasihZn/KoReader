--[[--
The icon window: hold any icon of UniOS and it opens for that icon.

It is the Holy Cart suit window (github.com/TheMasihZn/HolyCart, suits/): 302 symbols, each made by a formula, with
their family and formula shown, a colour and a preview. Here it also has a tile, a button that puts the symbol on
the app or menu line, one that goes back to the standard icon, and one that opens it on the drawing sheet of the
Icons app to change its lines by hand. After the 302 symbols come all characters there are (apps/kos/characters.lua), by group and
by words in Persian, English and Italian; they are used in the same way. Under the title it says how much the icon tells beside
the icons of all programs, and which of them it is taken for most easily (apps/kos/infospace.lua).

    IconEditor.open{ name = "kos.app.files", title = "Files", about = "Opens: …", menu = function() … end }
        name    what the icon is saved as (see apps/kos/appicons.lua)
        menu    optional: opens the app's own menu (pin, open…)
    IconEditor.open{ title = "Characters" }     without a name: to look, copy and draw; the program Characters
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
    local Characters = require("apps/kos/characters")
    local found = Characters.search(suits, query, family)
    for i, s in ipairs(suits) do
        if not s.char and (not family or s.family:match("^[^+]*") == family)
            and (query == "" or (s.id .. " " .. s.name .. " " .. s.family .. " " .. s.formula):lower():find(query, 1, true)) then
            out[#out + 1] = i
        end
    end
    for _, i in ipairs(found) do out[#out + 1] = i end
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
    local Characters, InfoSpace = require("apps/kos/characters"), require("apps/kos/infospace")
    local suits = state.suits
    local GROUPS = { people = _("People"), nature = _("Nature"), food = _("Food"), activities = _("Activities"), travel = _("Travel"), objects = _("Objects"),
        symbols = _("Signs"), punctuation = _("Punctuation"), arrows = _("Arrows"), bullets = _("Bullets"), pictures = _("Pictures"), currency = _("Money"),
        math = _("Mathematics"), letters = _("Letters") }
    local Panel = Style.panel():extend{}
    local charFace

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
        for _i, g in ipairs(Characters.GROUPS) do add(GROUPS[g], g) end
        for _i, f in ipairs(IconEditor.families(AppIcons.suits())) do add(f, f) end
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
    local seek = require("apps/kos/ui/seekbar"):new{ width = w - 2 * dp(12), height = dp(30), show_parent = window,
        get = function() return state.page, state.pages or 1 end, go = function(page) state.page = page redraw() end }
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
        local file
        if picked then file = AppIcons.pictureOf(picked, look())
        elseif state.name then file = AppIcons.userFile(state.name) or state.now or AppIcons.file(state.name, state.text)
        else file = AppIcons.file("kos.app.characters") end
        if file then Style.paintIcon(p.bb, file, p.x + pad, p.y + pad, big, AppIcons.isColoured(file)) end
        local tx, tw = pad + big + dp(12), inner - big - dp(12)
        p:text(state.title, tx, pad, tw, c.text, { size = 18, bold = true })
        p:text(state.about, tx, pad + dp(26), tw, c.text2, { size = 13 })
        p:text(picked and T(_("%1 · %2"), picked.name, picked.formula) or state.name and _("Tap a symbol below to use it as the icon.") or _("Tap a character."),
            tx, pad + dp(43), tw, c.text2, { size = 13 })
        -- its place in the font of all icons (apps/kos/iconfont.lua) or in Unicode: a tap copies the character
        local IconFont = require("apps/kos/iconfont")
        local letter = picked and "symbol." .. picked.id or state.name and IconFont.nameOf(state.name)
        if letter and not IconFont.find(letter) and state.now then letter = IconFont.nameOf(state.now) end
        local char = picked and picked.char or letter and IconFont.char(letter)
        local function copy()
            require("device").input.setClipboardText(char)
            UIManager:show(require("ui/widget/notification"):new{ text = T(_("Copied: %1"), char) })
        end
        if char then
            p:text(T(_("Character %1, tap to copy"), picked and picked.char and picked.formula or IconFont.address(letter)), tx, pad + dp(60), tw, c.accent, { size = 13 })
            p:hit(tx, pad + dp(56), tw, dp(20), copy)
        end
        -- how much it tells beside the icons of all programs, as large as in the taskbar
        if file and state.name and state.name:find("^kos%.app%.") then
            local key = file .. state.name
            if state.told_key ~= key then
                state.told_key, state.told = key, nil
                local files, names = { file }, { state.title }
                for _i, app in ipairs(Style.apps()) do
                    local own = "kos.app." .. app.id
                    if own ~= state.name then files[#files + 1], names[#names + 1] = AppIcons.file(own), app.title end
                end
                local ok, bits, of, other = pcall(InfoSpace.icon, files, 1, dp(24))
                if ok then
                    state.told = T(_("Tells %1 of %2 bits, nearest: %3"), ("%.1f"):format(bits), ("%.1f"):format(of), names[other] or "")
                end
            end
            if state.told then p:text(state.told, tx, pad + dp(77), tw, c.text2, { size = 13 }) end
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
        local y = pad + dp(102)
        local names = { black = _("Dark tile"), white = _("White tile"), none = _("No tile") }
        local bw = math.floor((inner - 2 * gap) / 3)
        for i, tile in ipairs(TILES) do
            button(names[tile], pad + (i - 1) * (bw + gap), y, bw, function() state.tile = tile; redraw() end, state.tile == tile)
        end
        y = y + dp(36) + gap
        local dot = math.min(dp(30), math.floor(inner / (#COLOURS + 1)) - gap)
        for i, hex in ipairs(COLOURS) do
            local x = pad + (i - 1) * math.floor(inner / (#COLOURS + 1))
            if state.color == hex then p:round(x - dp(3), y - dp(3), dot + dp(6), dot + dp(6), math.floor(dot / 2) + dp(3), c.accent) end
            p:pure(x, y, dot, dot, math.floor(dot / 2), hexRGB(hex))
            p:hit(x - dp(4), y - dp(4), dot + dp(10), dot + dp(8), function() state.color = hex; redraw() end)
        end
        do -- any other colour
            local x = pad + #COLOURS * math.floor(inner / (#COLOURS + 1))
            local own = state.own_color
            if own and state.color == own then p:round(x - dp(3), y - dp(3), dot + dp(6), dot + dp(6), math.floor(dot / 2) + dp(3), c.accent) end
            if own then p:pure(x, y, dot, dot, math.floor(dot / 2), hexRGB(own))
            else p:card(x, y, dot, dot, math.floor(dot / 2), c.card, c.pill) end
            if not own then p:text("+", x, y, dot, c.text, { size = 18, align = "center", middle = dot }) end
            p:hit(x - dp(4), y - dp(4), dot + dp(10), dot + dp(8), function()
                require("apps/kos/ui/colorpicker").open{ title = _("Colour"), value = own or state.color,
                    changed = function(hex) state.own_color, state.color = hex, hex redraw() end }
            end)
        end
        y = y + dot + gap + dp(4)

        -- which symbols
        bw = math.floor((inner - gap) / 2)
        button(T(_("Family: %1"), GROUPS[state.family] or state.family or _("all")), pad, y, bw, chooseFamily)
        button((state.query or "") ~= "" and T(_("Search: %1"), state.query) or _("Search"), pad + bw + gap, y, bw, search)
        y = y + dp(36) + gap

        -- the buttons at the bottom, two rows
        local by = h - pad - 2 * dp(36) - gap
        if not state.name then
            button(_("Copy"), pad, by, inner, copy, char ~= nil, char ~= nil)
        else button(_("Use this icon"), pad, by, bw, function()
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
        end, false, AppIcons.userFile(state.name) ~= nil) end
        by = by + dp(36) + gap
        local third = state.menu and math.floor((inner - gap) / 2) or inner
        button(_("Draw it by hand"), pad, by, third, function()
            local icons = require("pluginloader"):getPluginInstance("icons")
            if not icons then return end
            window:close(true)
            if state.name then icons:editIcon(state.name, picked) else icons:drawFrom(picked) end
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
            if suits[n].char then -- in the font it is made from, whatever other fonts have for it
                charFace = charFace or require("ui/font"):getFace(Characters.FONT, 28)
                local t = require("ui/widget/textwidget"):new{ text = suits[n].char, face = charFace, fgcolor = Style.color(c.text), padding = 0 }
                local s = t:getSize()
                t:paintTo(p.bb, p.x + x + math.floor((cw - s.w) / 2), p.y + cy + math.floor((cell - s.h) / 2))
                t:free()
            else
                local f = AppIcons.suitFile(n)
                if f then Style.paintIcon(p.bb, f, p.x + x + math.floor((cw - size) / 2), p.y + cy + math.floor((cell - size) / 2), size) end
            end
            p:hit(x, cy, cw, cell, function() state.pick = n; redraw() end, function()
                UIManager:show(require("ui/widget/infomessage"):new{
                    text = suits[n].char and suits[n].char .. "  " .. suits[n].formula .. "\n" .. suits[n].cell:gsub("|", ", "):gsub(",(%u%u:)", "\n%1"):gsub("(%u%u):", "%1: ") or suits[n].id .. ": " .. suits[n].name .. "\n" .. _("Formula") .. ": " .. suits[n].formula .. "\n" .. _("Parameters") .. ": " .. suits[n].params,
                })
            end)
        end
        local ny = y + rows * cell
        if #state.shown == 0 then p:text(_("Nothing found"), pad, ny, inner, c.text2, { size = 13, align = "center", middle = nav }) end
        seek.height, seek.dimen.h = nav, nav
        seek:paintTo(p.bb, p.x + pad, p.y + ny)
    end

    local panel = Panel:new{ width = w, height = h }
    panel[1] = seek
    return panel
end

function IconEditor.open(opts)
    local _ = require("gettext")
    local suits = {}
    for _i, s in ipairs(AppIcons.suits()) do suits[#suits + 1] = s end
    for _i, s in ipairs(require("apps/kos/characters").list()) do suits[#suits + 1] = s end
    local state = { suits = suits, family = opts.family,
        name = opts.name, title = opts.title, about = opts.about or "", text = opts.text, now = opts.now, menu = opts.menu,
        tile = opts.tile or "black", color = COLOURS[1], page = 1, shown = IconEditor.filter(suits, opts.family),
    }
    local Windows = require("apps/kos/windows")
    for _i, a in ipairs(Style.apps()) do if a.id == (opts.name and "icons" or "characters") then Windows.launching_app = a end end
    local window = require("apps/kos/appwindow"):open{
        title = opts.name and _("Icon") or opts.title,
        max_content_dp = 560,
        build = function(window, w, h) return drawPanel(state, window, w, h) end,
        on_close = function() AppIcons.freeSuits() require("apps/kos/characters").free() end,
    }
    Windows.launching_app = nil
    if opts.name then window._leaving_for_home = true end -- closing it goes back to where the icon was held, not to Home
    return window
end

return IconEditor
