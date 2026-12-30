--[[--
Animator: a text in a fire (apps/kos/animator.lua). The screen is the one of all simulations (apps/kos/simwindow.lua).
File: <home>/animator/animator.record; lines are only added to it.
]]
local Animator = require("apps/kos/animator")
local Blitbuffer = require("ffi/blitbuffer")
local Entropy = require("apps/kos/entropycalc")
local Home = require("apps/kos/home")
local LatexArt = require("apps/kos/latexart")
local SimWindow = require("apps/kos/simwindow")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local util = require("util")
local _ = require("gettext")

local App = WidgetContainer:extend{ name = "animator", is_doc_only = false }

local cfg = { n = 32, height = 5 }
local TEXT = "this ☟ = ☝"
local params = {
    { key = "n", name = _("Tensor, n × n"), options = { 32, 48, 16 } },
    { key = "height", name = _("Height of the fire"), min = 1, max = 9, step = 1 },
}

local function start(fire, text)
    local s = { text = text, player = Animator.play(fire) }
    s.player:step()
    s.H = Entropy.shannon(s.player:state())
    return s
end

local function make(text)
    return start(Animator.fire(cfg.n, cfg.height), text or TEXT)
end

local function advance(s)
    s.player:step()
    local H = Entropy.shannon(s.player:state())
    s.dS, s.H = H - s.H, H
end

--- The text as large as it fits, as a mask; made once for each size.
local function mask(s, w, h)
    if s.mask and s.mask_w == w and s.mask_h == h then return s.mask end
    if s.mask then s.mask:free() end
    local Font = require("ui/font")
    local TextWidget = require("ui/widget/textwidget")
    local lines = util.splitToArray(LatexArt.unicode(s.text), "\n")
    local function set(size)
        local face, all, wide = Font:getFace("tfont", size), {}, 1
        for i, line in ipairs(lines) do
            all[i] = TextWidget:new{ text = line, face = face, fgcolor = Blitbuffer.COLOR_WHITE }
            wide = math.max(wide, all[i]:getSize().w)
        end
        return all, wide, math.max(1, #all * (all[1] and all[1]:getSize().h or 1))
    end
    local function free(all) for _i, t in ipairs(all) do t:free() end end
    local all, wide, high = set(40)
    free(all)
    local size = math.max(6, math.min(300, math.floor(40 * math.min(w * 0.9 / wide, h * 0.9 / high))))
    all, wide, high = set(size)
    local bb = Blitbuffer.new(math.min(w, wide), math.min(h, high), Blitbuffer.TYPE_BB8)
    for i, t in ipairs(all) do t:paintTo(bb, math.floor((bb:getWidth() - t:getSize().w) / 2), (i - 1) * t:getSize().h) end
    free(all)
    s.mask, s.mask_w, s.mask_h = bb, w, h
    return bb
end

--- From the ink to the secondary colour of the theme.
local function shades()
    local Screen = require("device").screen
    local hot = require("apps/kos/winstyle").palette(Screen.night_mode).opposite
    local ink = Screen.night_mode and 255 or 0
    local out = {}
    for i = 0, Animator.SHADES do
        local c = {}
        for j = 1, 3 do
            c[j] = math.floor(ink + (hot[j] - ink) * i / Animator.SHADES + 0.5)
            if Screen.night_mode then c[j] = 255 - c[j] end -- the finished picture is turned round at night
        end
        out[i] = Blitbuffer.ColorRGB32(c[1], c[2], c[3], 0xFF)
    end
    return out
end

local function scene(s)
    return { paint = function(bb, x, y, w, h)
        local m, color = mask(s, w, h), shades()
        local mw, mh = m:getWidth(), m:getHeight()
        x, y = x + math.floor((w - mw) / 2), y + math.floor((h - mh) / 2)
        Animator.show(s.player, mw, mh, math.max(3, math.floor(mh / s.player.fire.n / 2)), function(px, py, pw, ph, heat)
            bb:colorblitFromRGB32(m, x + px, y + py, px, py, pw, ph, color[heat])
        end)
    end }
end

local function formulas(s)
    local changed = 0
    for count, sign in s.player.change:gmatch("(%d*)(%D)") do if sign ~= "." then changed = changed + (tonumber(count) or 1) end end
    return {
        ("S_{%d}: H = %.3f bits%s"):format(s.player.k, s.H, s.dS and (", \\Delta S = %+.3f"):format(s.dS) or ""),
        "F_k = \\max(0, W F_{k-1} - b_k)",
        _("Changes in this frame:") .. (" %d / %d"):format(changed, s.player.fire.n ^ 2),
    }
end

local function path() return Home.get() .. "/animator/animator.record" end

--- Another text or fire is added to the record.
local function save(s)
    local f = util.readFromFile(path(), "rb") or ""
    local more = Animator.add(f, s.player.fire, s.text)
    if more == "" then return end
    util.makePath((path():gsub("/[^/]*$", "")))
    local out = io.open(path(), "ab")
    if not out then return end
    out:write(more)
    out:close()
end

local function ask(s, set)
    local InputDialog = require("ui/widget/inputdialog")
    local d
    d = InputDialog:new{ title = _("Text"), input = s.text, allow_newline = true, buttons = {{
        { text = _("Cancel"), id = "close", callback = function() UIManager:close(d) end },
        { text = _("OK"), callback = function()
            local text = util.trim(d:getInputText())
            UIManager:close(d)
            if text ~= "" then set(start(s.player.fire, text)) end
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
    local fire, text
    if file then
        fire, text = Animator.read(util.readFromFile(file, "rb") or "")
        if not fire then
            return UIManager:show(require("ui/widget/infomessage"):new{ text = _("There is no animation in this file.") })
        end
        cfg.n, cfg.height = fire.n, fire.height
    end
    local current = text
    local win
    win = SimWindow.open{
        id = "animator", fresh = file ~= nil,
        title = _("Animator"),
        make = function() return make(current) end,
        advance = advance, scene = scene, formulas = formulas,
        params = params, values = cfg,
        changed = function(s) return make(s.text) end,
        keep = function(s)
            save(s)
            return { text = s.text, k = s.player.k }
        end,
        again = function(s, data)
            s.text, current = data.text, data.text
            while s.player.k < math.min(data.k, #s.player.fire) do advance(s) end
        end,
        actions = {
            { text = _("Text…"), callback = function(s, set) ask(s, function(new) current = new.text set(new) end) end },
            { text = _("Entropy frames, one by one"), callback = function(s, _set, stop) stop() frames(s, win) end },
        },
        fps = 24,
        time = {
            whole = true, now = function(s) return s.player.k end, length = function(s) return #s.player.fire end,
            go = function(s, k)
                if k < s.player.k then s.player = Animator.play(s.player.fire) end
                while s.player.k < k do s.player:step() end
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
