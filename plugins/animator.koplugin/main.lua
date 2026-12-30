--[[--
Animator: a text in a fire (apps/kos/animator.lua). The letters can be chosen and stretched (apps/kos/letters.lua); the fire is only on the line
around them. The screen is the one of all simulations (apps/kos/simwindow.lua). It opens with the formula of the start of UniOS (motto.txt, a copy of
the one that tools/motto.py in IntellijCommunityAndroid writes). File: <home>/animator/animator.record; lines are only added to it.
Fire is the animation of UniOS and the first choice. Others are .formulas files in <Q>/formulas (apps/kos/formulafield.lua), made in IntelliJ or
anywhere; they are seen only when they are chosen here.
]]
local Animator = require("apps/kos/animator")
local Blitbuffer = require("ffi/blitbuffer")
local Field = require("apps/kos/formulafield")
local Entropy = require("apps/kos/entropycalc")
local Home = require("apps/kos/home")
local LatexArt = require("apps/kos/latexart")
local Letters = require("apps/kos/letters")
local SimWindow = require("apps/kos/simwindow")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local util = require("util")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "animator", is_doc_only = false }

local FIRE = _("Fire")
local cfg = { outline = 3, n = 32, heat = 5, formula = FIRE }
local HEAT = { key = "heat", name = _("Heat"), min = 1, max = 9, step = 1 }
local params = {
    { key = "outline", name = _("Line around the letters"), unit = "px", min = 1, max = 20, step = 1 },
    { key = "n", name = _("Tensor, n × n"), options = { 32, 48, 16 } },
}
local COMMON = #params
local CHOICE = { key = "formula", name = _("Animation"), options = { FIRE } } -- to be seen only when there is something to choose
local formula = {} -- which formula each id is
for _i, f in ipairs(require("apps/kos/animations")) do formula[f.id] = f end
local own = {} -- the formulas from files, by the name of the file

--- Every animation in <Q>/formulas, and the one in `file`, wherever it is. Gives back the name of that one, or what is wrong with it.
local function library(file)
    local lfs, folder = require("libs/libkoreader-lfs"), require("apps/kos/qfractal").here() .. "/formulas"
    local options, name, wrong = {}, nil, nil
    own = {}
    local function take(path)
        local f, errors = Field.read(util.readFromFile(path, "rb") or "")
        if not f then return nil, errors[1] end
        local called = path:match("([^/]*)%.[^.]*$")
        while own[called] or called == FIRE do called = called .. " 2" end
        own[called], options[#options + 1] = f, called
        return called
    end
    if file then name, wrong = take(file) end
    if lfs.attributes(folder, "mode") == "directory" then
        for entry in lfs.dir(folder) do
            local path = folder .. "/" .. entry
            if entry:find("%.formulas$") and entry:sub(1, 1) ~= "." and path ~= file then take(path) end
        end
    end
    table.sort(options)
    table.insert(options, 1, FIRE)
    CHOICE.options = options
    return name, wrong
end

local function inputKey(input) return "in " .. cfg.formula .. " " .. input.name end

--- The controls of the chosen animation: its inputs.
local function controls()
    for i = #params, COMMON + 1, -1 do params[i] = nil end
    local f = own[cfg.formula]
    if not f then cfg.formula = FIRE end
    if #CHOICE.options > 1 then params[COMMON + 1] = CHOICE end
    if not f or f.usesHeat then params[#params + 1] = HEAT end
    for _i, input in ipairs(f and f.inputs or {}) do
        local key = inputKey(input)
        cfg[key] = cfg[key] or input.default
        params[#params + 1] = { key = key, name = input.name, min = input.min, max = input.max, step = input.step }
    end
end

--- The chosen animation, computed. One that can't be computed says why, and the fire is there again.
local function burn()
    local f = own[cfg.formula]
    if f then
        local values = {}
        for _i, input in ipairs(f.inputs) do values[input.name] = cfg[inputKey(input)] end
        f = f:with(values)
        local ok, fire = pcall(Animator.fire, cfg.n, cfg.heat, f)
        if ok then
            formula[f.id] = f
            return fire
        end
        UIManager:show(require("ui/widget/infomessage"):new{ text = cfg.formula .. ": " .. (type(fire) == "table" and fire.text or tostring(fire)) })
        cfg.formula = FIRE
        controls()
    end
    return Animator.fire(cfg.n, cfg.heat)
end

--- A letter, or an Arabic word, as shapes with 100 to the em. The ones of a text are often the same.
local glyphs = {}
local function glyph(word)
    if glyphs[word] then return glyphs[word] end
    local IconFont = require("apps/kos/iconfont")
    local Font, EDGE = require("ui/font"), 24
    local face = Font:getFace("tfont", math.floor(96 * 20 / Font:getFace("tfont", 20).size)) -- 96 pixels on every screen
    local t = require("ui/widget/textwidget"):new{ text = word, face = face, fgcolor = Blitbuffer.COLOR_WHITE, padding = 0 }
    local size, base = t:getSize(), t:getBaseline()
    local em = face.size
    local w, h, ink = size.w + 2 * EDGE, size.h + 2 * EDGE, {}
    local bb = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
    t:paintTo(bb, EDGE, EDGE)
    t:free()
    for y = 0, h - 1 do for x = 0, w - 1 do ink[y * w + x] = bb:getPixel(x, y):getColor8().a / 255 end end
    bb:free()
    local out = { wide = size.w * 100 / em }
    for _i, ring in ipairs(IconFont.outline(ink, w, h)) do
        local r = IconFont.simplify(ring, 0.15)
        for i = 1, #r, 2 do r[i], r[i + 1] = (r[i] - EDGE) * 100 / em, (r[i + 1] - EDGE - base) * 100 / em end
        if #r >= 6 then out[#out + 1] = r end
    end
    glyphs[word] = out
    return out
end

--- What is shown: typed text, or letters as apps/kos/letters.lua writes them.
local function written(s, text, kind)
    local doc
    if kind == "letters" then doc = Letters.read(text) else doc = Letters.set(text, glyph, LatexArt.unicode) end
    if not doc then return false end
    s.text, s.kind, s.doc = text, kind, doc
    s.picked, s.turn, s.view, s.picture = nil, nil, nil, nil
    return true
end

local function start(fire, text, kind)
    local s = { player = Animator.play(fire) }
    s.player:step()
    s.H = Entropy.shannon(s.player:state())
    if not (text and written(s, text, kind)) then written(s, util.readFromFile(App.path .. "/motto.txt", "rb"), "letters") end
    return s
end

local function make(text, kind) return start(burn(), text, kind) end

local function advance(s)
    s.player:step()
    local H = Entropy.shannon(s.player:state())
    s.dS, s.H = H - s.H, H
end

---------------------------------------------------------------- the picture

--- Lines as a mask: white where they are.
local function mask(s, w, h, more, set)
    local svg = Letters.svg(s.doc, w, h, s.view, more, set)
    local bb = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
    local image = require("ui/renderimage"):renderSVGImageDataWithCRengine(svg, #svg, w, h)
    if image then
        bb:blitFrom(image, 0, 0, 0, 0, w, h) -- black on white
        image:free()
        bb:invertRect(0, 0, w, h)
    end
    return bb
end

--- Both masks, made again only when the letters, the choice, the line or the room is another.
local function picture(s, w, h)
    local p = s.picture
    if p and p.w == w and p.h == h and p.px == cfg.outline then return p end
    if p then p.ink:free() p.edge:free() end
    if not s.view or s.view.w ~= w or s.view.h ~= h then
        local x0, y0, x1, y1 = Letters.box(s.doc)
        local scale = math.min(w * 0.86 / math.max(1, x1 - x0), h * 0.86 / math.max(1, y1 - y0))
        s.view = { w = w, h = h, scale = scale, x = w / 2 - (x0 + x1) / 2 * scale, y = h / 2 - (y0 + y1) / 2 * scale }
    end
    p = { w = w, h = h, px = cfg.outline, ink = mask(s, w, h, 0), edge = mask(s, w, h, cfg.outline, s.picked) }
    s.picture = p
    return p
end

local function changed(s) -- the letters or the choice; the masks of before are freed when the next are made
    if s.picture then s.picture.w = nil end
    return true
end

--- The line around the letters: always seen, and hotter where the fire is. From the paper to the secondary colour of the theme.
local FLOOR = 0.3
local function shades()
    local dark = require("device").screen.night_mode
    local hot, out = require("apps/kos/winstyle").palette(dark).opposite, {}
    for i = 0, Animator.SHADES do
        local c, a = {}, FLOOR + (1 - FLOOR) * i / Animator.SHADES
        for j = 1, 3 do
            local v = dark and 255 - hot[j] or hot[j] -- the finished picture is turned round at night
            c[j] = math.floor(255 + (v - 255) * a + 0.5)
        end
        out[i] = Blitbuffer.ColorRGB32(c[1], c[2], c[3], 0xFF)
    end
    return out
end

local function scene(s)
    return { paint = function(bb, x, y, w, h)
        local p, color = picture(s, w, h), shades()
        Animator.show(s.player, w, h, math.max(2, math.floor(math.min(w, h) / s.player.fire.n / 3)), function(px, py, pw, ph, heat)
            bb:colorblitFromRGB32(p.edge, x + px, y + py, px, py, pw, ph, color[heat])
        end)
        bb:colorblitFrom(p.ink, x, y, 0, 0, w, h, Blitbuffer.COLOR_BLACK) -- whole and on top: the letters can always be read
        if s.lasso then
            for i = 3, #s.lasso, 2 do
                local ax, ay, bx, by = s.lasso[i - 2], s.lasso[i - 1], s.lasso[i], s.lasso[i + 1]
                local n = math.max(1, math.floor(math.max(math.abs(bx - ax), math.abs(by - ay)) / 3))
                for k = 0, n - 1 do
                    local lx, ly = math.floor(ax + (bx - ax) * k / n), math.floor(ay + (by - ay) * k / n)
                    if lx >= 0 and ly >= 0 and lx < w - 1 and ly < h - 1 then bb:paintRect(x + lx, y + ly, 2, 2, Blitbuffer.COLOR_BLACK) end
                end
            end
        end
    end }
end

---------------------------------------------------------------- the finger

local function key(set)
    local out = {}
    for i in pairs(set or {}) do out[#out + 1] = i end
    table.sort(out)
    return table.concat(out, " ")
end

--- Each tap on the same letter takes the next group it is in: its row, its column, its size, itself.
local function tap(s, x, y, near)
    local i = Letters.at(s.doc, x, y, near)
    if not i then s.picked, s.turn = nil, nil return changed(s) end
    local before = s.turn and s.turn.i == i and key(s.picked) == s.turn.key and s.turn.kind or 0
    for step = 1, #Letters.KINDS do
        local kind = (before + step - 1) % #Letters.KINDS + 1
        local set = Letters.group(s.doc, i, Letters.KINDS[kind])
        if key(set) ~= key(s.picked) then
            s.picked, s.turn = set, { i = i, kind = kind, key = key(set) }
            return changed(s)
        end
    end
end

--- Which sides of the chosen letters a finger that comes down at x, y takes along: { x0, y0, x1, y1, sx, sy } or nil.
local function grip(s, x, y, near)
    if not s.picked then return nil end
    local x0, y0, x1, y1 = Letters.box(s.doc, s.picked)
    if x < x0 - near or x > x1 + near or y < y0 - near or y > y1 + near then return nil end
    local function side(v, from, to) -- the outer thirds
        local third = math.max(0, (to - from) / 3)
        return v < from + third and -1 or v > to - third and 1 or 0
    end
    local g = { x0 = x0, y0 = y0, x1 = x1, y1 = y1, sx = side(x, x0, x1), sy = side(y, y0, y1) }
    return (g.sx ~= 0 or g.sy ~= 0) and g or nil
end

local function stretched(s, g, dx, dy)
    local w, h = math.max(1, g.x1 - g.x0), math.max(1, g.y1 - g.y0)
    local function factor(d, side, long) return side == 0 and 1 or math.max(0.1, math.min(20, (long + side * d) / long)) end
    s.doc = Letters.read(g.text)
    s.doc.outline = nil
    Letters.stretch(s.doc, s.picked, g.sx < 0 and g.x1 or g.x0, g.sy < 0 and g.y1 or g.y0, factor(dx, g.sx, w), factor(dy, g.sy, h))
    s.kind, s.text = "letters", Letters.write(s.doc)
end

local function touch(s, what, x, y, x0, y0)
    local v = s.view
    if not v then return false end
    local near = require("apps/kos/winstyle").dp(24) / v.scale
    local function back(px, py) return (px - v.x) / v.scale, (py - v.y) / v.scale end
    local ux, uy = back(x, y)
    if what == "tap" then return tap(s, ux, uy, near) end
    local dx, dy = back(x0, y0)
    if not s.grip and not s.lasso then
        s.grip = grip(s, dx, dy, near)
        if s.grip then s.grip.text = Letters.write(s.doc) else s.lasso = { x0, y0 } end
    end
    if s.grip then
        stretched(s, s.grip, ux - dx, uy - dy)
        if what == "up" then s.grip, s.view = nil, nil end -- all of it in the picture again
        return changed(s)
    end
    s.lasso[#s.lasso + 1], s.lasso[#s.lasso + 2] = x, y
    if what == "up" then
        local ring = {}
        for i = 1, #s.lasso, 2 do ring[i], ring[i + 1] = back(s.lasso[i], s.lasso[i + 1]) end
        local set = Letters.lasso(s.doc, ring)
        s.picked, s.turn, s.lasso = next(set) and set or nil, nil, nil
        return changed(s)
    end
    return true
end

local function formulas(s)
    local moved = 0
    for count, sign in s.player.change:gmatch("(%d*)(%D)") do if sign ~= "." then moved = moved + (tonumber(count) or 1) end end
    local f = formula[s.player.fire.id]
    return {
        ("S_{%d}: H = %.3f bits%s"):format(s.player.k, s.H, s.dS and (", \\Delta S = %+.3f"):format(s.dS) or ""),
        f and (f.tex and f.tex[#f.tex] or f.formula) or cfg.formula,
        _("Changes in this frame:") .. (" %d / %d"):format(moved, s.player.fire.n ^ 2),
        _("Tap a letter: its row, column, size or itself. Draw around letters to choose them; pull a side to stretch them."),
    }
end

---------------------------------------------------------------- files

local function path() return Home.get() .. "/animator/animator.record" end

--- Another text or fire is added to the record. UniOS keeps it for itself: no question about a place that no other program has.
local function save(s)
    local FileGate = require("apps/kos/filegate")
    return FileGate.as(FileGate.SYSTEM, function()
        local f = util.readFromFile(path(), "rb") or ""
        local more = Animator.add(f, s.player.fire, s.text, s.kind)
        if more == "" then return end
        util.makePath((path():gsub("/[^/]*$", "")))
        local out = io.open(path(), "ab")
        if not out then return end
        out:write(more)
        out:close()
    end)
end

--- The start of UniOS takes the letters and the fire from here (motion/…/Motto.kt); without these files it has its own.
local function useAtStart(s)
    local folder = require("datastorage"):getDataDir() .. "/settings/"
    s.doc.outline = cfg.outline
    local done = true
    for name, text in pairs{ ["motto.txt"] = Letters.write(s.doc), ["fire.record"] = Animator.add("", s.player.fire, "motto") } do
        local f = io.open(folder .. name .. ".new", "wb") -- whole or not at all
        local ok = f and f:write(text)
        if f then f:close() end
        done = ok and os.rename(folder .. name .. ".new", folder .. name) and done
    end
    s.doc.outline = nil
    UIManager:show(require("ui/widget/infomessage"):new{ text = done and _("UniOS starts with this from now on.") or _("It could not be saved.") })
end

local function ask(s, set)
    local InputDialog = require("ui/widget/inputdialog")
    local d
    d = InputDialog:new{ title = _("Text"), input = s.kind == "text" and s.text or "", allow_newline = true, buttons = {{
        { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
        { text = _("OK"), callback = function()
            local text = util.trim(d:getInputText())
            UIManager:close(d)
            if text ~= "" then set(start(s.player.fire, text, "text")) end
        end },
    }} }
    UIManager:show(d)
    d:onShowKeyboard()
end

local function frames(s, win)
    local EntropyFrames = require("apps/kos/entropyframes")
    local p, states = Animator.play(s.player.fire), {}
    for k = 1, #p.fire do
        p:step()
        states[k] = p:state()
    end
    EntropyFrames.show(EntropyFrames.chain(states), "animator", "Animator", win)
end

function App:open(file)
    local fire, text, kind
    local formulas_file = file and file:find("%.formulas$")
    local name, wrong = library(formulas_file and file)
    if formulas_file then
        if not name then
            return UIManager:show(require("ui/widget/infomessage"):new{ text = wrong and _("Line") .. " " .. wrong.line .. ": " .. wrong.text
                or _("There is no animation in this file.") })
        end
        cfg.formula = name
    elseif file then
        fire, text, kind = Animator.read(util.readFromFile(file, "rb") or "")
        if not fire then
            return UIManager:show(require("ui/widget/infomessage"):new{ text = _("There is no animation in this file.") })
        end
        cfg.n, cfg.heat, cfg.formula = fire.n, fire.heat, FIRE
        if fire.id == "fire" then fire = nil end
    end
    controls()
    local win
    win = SimWindow.open{
        id = "animator", fresh = file ~= nil,
        title = _("Animator"),
        before = function(record)
            local f = record.values and record.values.formula
            if own[f] then cfg.formula = f controls() end
        end,
        make = function() -- a formula that this device doesn't have is played as it is in the file
            local s = fire and start(fire, text, kind) or make(text, kind)
            fire = nil
            return s
        end,
        advance = advance, scene = scene, formulas = formulas, touch = touch,
        params = params, values = cfg,
        changed = function(s, name)
            if name == "outline" then return end
            local was = cfg.formula
            if name == "formula" then controls() end
            local new = start(burn(), s.text, s.kind)
            new.picked = s.picked
            return new, name == "formula" or was ~= cfg.formula
        end,
        keep = function(s)
            save(s)
            return { text = s.text, kind = s.kind, k = s.player.k, picked = key(s.picked) }
        end,
        again = function(s, data)
            if not written(s, data.text, data.kind) then return end
            text, kind = data.text, data.kind
            local set = {}
            for i in data.picked:gmatch("%d+") do set[tonumber(i)] = s.doc[tonumber(i)] and true end
            s.picked = next(set) and set or nil
            while s.player.k < math.min(data.k, #s.player.fire) do advance(s) end
        end,
        actions = {
            { text = _("Text…"), callback = function(s, set) ask(s, function(new) text, kind = new.text, new.kind set(new) end) end },
            { text = _("Formula of the start"), callback = function(s, set) text, kind = nil, nil set(start(s.player.fire)) end },
            { text = _("Use at start"), callback = useAtStart },
            { text = _("Entropy frames, one by one"), callback = function(s, _set, stop) stop() frames(s, win) end },
        },
        fps = 24,
        time = {
            whole = true, now = function(s) return s.player.k end, length = function(s) return #s.player.fire end,
            go = function(s, k)
                s.player:go(k)
                s.H, s.dS = Entropy.shannon(s.player:state()), nil
            end,
        },
    }
end

function App:init()
    local ok, FileHandlers = pcall(require, "apps/kos/filehandlers")
    if ok then
        FileHandlers:register{ id = "animator", title = _("Animator"), extensions = { "animator" }, open = function(file) self:open(file) end }
    end
end

function App:launchApp() self:open() end

return App
