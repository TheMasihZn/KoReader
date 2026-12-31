-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Entropy frames: a chain of states, one page for each, turned over in KOReader's own page browser
(functions/entropyFrames.function).

masih, 2026-12-29: "we should use the page browser to show the entropy frames one by one inside KOReader."

A state is a list of weights (0 or more). Frame 0 is the whole state; every later one is told by what changed. The numbers are the
ones the theory's computed layer defines, nothing of its physical claims:

    H(k)        = -sum p_i log2 p_i                      bits, p = weights / their sum
    dS_F(k)     = H(k) - H(k-1)
    dTheta(k)   = arccos( p(k)·p(k-1) / |p(k)||p(k-1)| )  how far the state turned

    local chain = EntropyFrames.chain({ {1,1}, {1,3}, … }, { labels })
    EntropyFrames.pdf(chain, title, ratio)   the pages as a PDF with vector graphics; ratio = height / width of a page
    EntropyFrames.spread(n, steps)           an example: a sharp state spreads by a Markov chain
    EntropyFrames.show(chain, name, title, win)   writes <data folder>/entropyFrames/<name>.pdf, opens it with the page browser, one frame at a
                                             time; win = the program's window, which makes room and waits in the taskbar

All but `show` is plain Lua; test: tests/kos/entropyframestest.lua.
]]
local Entropy = require("apps/kos/entropycalc")

local EntropyFrames = { MOST = 1000 } -- pages

--- States that are empty or have a negative number are left out; what is shorter than the longest counts as 0 there.
function EntropyFrames.chain(states, labels)
    local n, chain = 0, { left_out = 0 }
    for _i, s in ipairs(states) do n = math.max(n, #s) end
    for i, s in ipairs(states) do
        local sum, ok = 0, true
        for _j, v in ipairs(s) do
            sum = sum + v
            if v < 0 then ok = false end
        end
        if not ok or sum <= 0 or sum == math.huge or #chain >= EntropyFrames.MOST then
            chain.left_out = chain.left_out + 1
        else
            local f, before, square = { p = {}, label = labels and labels[i] }, chain[#chain], 0
            for j = 1, n do
                f.p[j] = (s[j] or 0) / sum
                square = square + f.p[j] ^ 2
            end
            f.length = math.sqrt(square)
            f.H = Entropy.shannon(f.p)
            if before then
                local dot = 0
                for j = 1, n do dot = dot + f.p[j] * before.p[j] end
                f.dS = f.H - before.H
                f.dTheta = math.acos(math.min(1, dot / (f.length * before.length)))
            end
            chain[#chain + 1] = f
        end
    end
    chain.n = n
    chain.max = select(2, Entropy.bounds(n))
    return chain
end

--- One place of n is certain; with each step a quarter of every place goes to each neighbour. At the two ends it stays.
function EntropyFrames.spread(n, steps)
    local states, s = {}, {}
    for i = 1, n do s[i] = i == math.floor((n + 1) / 2) and 1 or 0 end
    states[1] = s
    for k = 1, steps do
        local t = {}
        for i = 1, n do t[i] = (s[i - 1] or s[i]) / 4 + s[i] / 2 + (s[i + 1] or s[i]) / 4 end
        states[k + 1], s = t, t
    end
    return states
end

---------------------------------------------------------------- the pages

local W, EDGE = 600, 40

local function num(v) return (("%.2f"):format(v):gsub("%.?0+$", "")) end
local function ascii(s) return (tostring(s):gsub("[^\32-\126]", "?"):gsub("[\\()]", "\\%0")) end

--- A line of text at x, y: { font, size, text, rise } … ; fonts: F Helvetica, B bold, S Symbol (D = Delta, Q = Theta).
local function text(out, x, y, parts)
    out[#out + 1] = ("BT 1 0 0 1 %s %s Tm"):format(num(x), num(y))
    for _i, p in ipairs(parts) do
        out[#out + 1] = ("/%s %s Tf %s Ts (%s) Tj"):format(p[1], num(p[2]), num(p[4] or 0), ascii(p[3]))
    end
    out[#out + 1] = "ET"
end

local function curve(chain, x, y, w, h)
    local out = {}
    local step = #chain > 1 and w / (#chain - 1) or 0
    for k, f in ipairs(chain) do
        out[k] = ("%s %s %s"):format(num(x + (k - 1) * step), num(y + (chain.max > 0 and f.H / chain.max or 0) * h), k == 1 and "m" or "l")
    end
    return table.concat(out, "\n") .. "\nS\n", step
end

local function page(chain, k, title, H, box, step)
    local f, before, out = chain[k], chain[k - 1], {}
    local top = 0
    for i = 1, #f.p do top = math.max(top, f.p[i], before and before.p[i] or 0) end
    text(out, EDGE, H - 66, { { "B", 40, "S" }, { "B", 22, tostring(k - 1), -9 }, { "F", 20, ("   frame %d of 0 ... %d"):format(k - 1, #chain - 1) } })
    text(out, EDGE, H - 98, { { "F", 17, title .. (f.label and ", " .. f.label or "") } })
    -- the state: pale = stayed, strong = came, empty outline = went; no colour is named, at night black is white
    local y0, y1 = box.y + box.h + 150, H - 125
    local bar = (W - 2 * EDGE) / #f.p
    local gap = math.min(2, bar * 0.15)
    local function rect(i, from, to)
        local scale = (y1 - y0) / top
        return ("%s %s %s %s re"):format(num(EDGE + (i - 1) * bar + gap / 2), num(y0 + from * scale), num(bar - gap), num((to - from) * scale))
    end
    local stayed, came, went = { "0.65 g" }, { "0 g" }, { "0.4 G 0.8 w" }
    for i, p in ipairs(f.p) do
        local q = before and before.p[i] or p
        if math.min(p, q) > 0 then stayed[#stayed + 1] = rect(i, 0, math.min(p, q)) end
        if p > q then came[#came + 1] = rect(i, q, p) elseif q > p then went[#went + 1] = rect(i, p, q) end
    end
    if #stayed > 1 then out[#out + 1] = table.concat(stayed, "\n") .. "\nf" end
    if #came > 1 then out[#out + 1] = table.concat(came, "\n") .. "\nf" end
    if #went > 1 then out[#out + 1] = table.concat(went, "\n") .. "\nS" end
    out[#out + 1] = ("0 g 0 G 1 w %d %s m %d %s l S"):format(EDGE, num(y0), W - EDGE, num(y0))
    text(out, EDGE, y0 - 20, { { "F", 14, before and "strong: came    outline: went    pale: stayed" or "the whole state; every later frame shows what changed" } })
    -- the numbers
    local y = box.y + box.h + 88
    text(out, EDGE, y, { { "F", 22, ("H = %.4f bits"):format(f.H) }, { "F", 15, ("   of at most %.4f"):format(chain.max) } })
    if before then
        text(out, EDGE, y - 34, { { "S", 22, "D" }, { "F", 22, "S" }, { "F", 13, "F", -5 }, { "F", 22, (" = %+.4f bits      "):format(f.dS) },
            { "S", 22, "DQ" }, { "F", 22, (" = %.2f deg"):format(math.deg(f.dTheta)) } })
    end
    -- the entropy of the whole chain: black up to this frame
    local x = box.x + (k - 1) * step
    out[#out + 1] = ("0.7 G 1 w %s %s %s %s re S 0.65 G 2 w /C Do"):format(num(box.x), num(box.y), num(box.w), num(box.h))
    out[#out + 1] = ("q 0 G 3 w 0 0 %s %s re W n /C Do Q"):format(num(x), num(H))
    local at = box.y + (chain.max > 0 and f.H / chain.max or 0) * box.h
    out[#out + 1] = ("0 G 9 w 1 J %s %s m %s %s l S"):format(num(x), num(at), num(x), num(at))
    text(out, box.x, box.y - 20, { { "F", 14, "H of all frames, from 0 to its highest possible value" } })
    return table.concat(out, "\n") .. "\n"
end

--- PDF 1.4 with the fonts every reader has. In the outline each ten frames are one entry: the ribbon of the page browser.
function EntropyFrames.pdf(chain, title, ratio)
    local H = math.floor(W * math.max(0.95, math.min(2, ratio or 4 / 3)) + 0.5)
    local box = { x = EDGE, y = 50, w = W - 2 * EDGE, h = H * 0.16 }
    local line, step = curve(chain, box.x, box.y, box.w, box.h)
    local objects = {}
    local function add(s) objects[#objects + 1] = s return #objects end
    local function stream(s, more) return ("<< %s/Length %d >>\nstream\n%sendstream"):format(more or "", #s, s) end
    add("<< /Type /Catalog /Pages 2 0 R /Outlines 3 0 R >>")
    add("") add("") -- pages and outline: when their children are known
    local fonts = {}
    for i, f in ipairs({ { "F", "Helvetica" }, { "B", "Helvetica-Bold" }, { "S", "Symbol" } }) do
        fonts[i] = ("/%s %d 0 R"):format(f[1], add(("<< /Type /Font /Subtype /Type1 /BaseFont /%s >>"):format(f[2])))
    end
    local form = add(stream(line, ("/Type /XObject /Subtype /Form /BBox [0 0 %d %d] "):format(W, H)))
    local resources = add(("<< /Font << %s >> /XObject << /C %d 0 R >> >>"):format(table.concat(fonts, " "), form))
    local kids, numbers = {}, {}
    for k = 1, #chain do
        local content = add(stream(page(chain, k, title, H, box, step)))
        numbers[k] = add(("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] /Resources %d 0 R /Contents %d 0 R >>"):format(W, H, resources, content))
        kids[k] = numbers[k] .. " 0 R"
    end
    objects[2] = ("<< /Type /Pages /Count %d /Kids [%s] >>"):format(#chain, table.concat(kids, " "))
    local first, entries = #objects + 1, math.ceil(#chain / 10)
    for i = 1, entries do
        local from, to = (i - 1) * 10, math.min(i * 10, #chain) - 1
        add(("<< /Title (S %s) /Parent 3 0 R /Dest [%d 0 R /Fit]%s%s >>"):format(from == to and from or from .. " - " .. to, numbers[from + 1],
            i > 1 and (" /Prev %d 0 R"):format(first + i - 2) or "", i < entries and (" /Next %d 0 R"):format(first + i) or ""))
    end
    objects[3] = ("<< /Type /Outlines /First %d 0 R /Last %d 0 R /Count %d >>"):format(first, first + entries - 1, entries)
    local out, at, offsets = { "%PDF-1.4\n" }, 9, {}
    for i, o in ipairs(objects) do
        offsets[i] = ("%010d 00000 n \n"):format(at)
        out[#out + 1] = ("%d 0 obj\n%s\nendobj\n"):format(i, o)
        at = at + #out[#out]
    end
    out[#out + 1] = ("xref\n0 %d\n0000000000 65535 f \n%strailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n"):format(#objects + 1,
        table.concat(offsets), #objects + 1, at)
    return table.concat(out)
end

---------------------------------------------------------------- in KOReader

function EntropyFrames.show(chain, name, title, win)
    local UIManager = require("ui/uimanager")
    local _ = require("gettext")
    local function say(message) UIManager:show(require("ui/widget/infomessage"):new{ text = message }) end
    if #chain == 0 then return say(_("There is no state to show yet. A state is a list of numbers, 0 or more.")) end
    local Screen = require("device").screen
    local util = require("util")
    local dir = require("datastorage"):getDataDir() .. "/entropyFrames" -- free for every program: a copy held back until the user agrees is invisible to the PDF engine
    util.makePath(dir)
    local file = dir .. "/" .. name .. ".pdf"
    local new = EntropyFrames.pdf(chain, title, Screen:getHeight() / Screen:getWidth() * 0.8) -- the rest is the ribbon and the title
    local changed = util.readFromFile(file, "rb") ~= new
    if changed then -- whole or not at all: the old one may be open just now
        local ok = util.writeToFile(new, file .. ".new") and os.rename(file .. ".new", file)
        if not ok then return say(_("The frames could not be saved:") .. "\n" .. file) end
    end
    local stack = UIManager._window_stack
    for i = #stack, 1, -1 do -- a page browser that is still open belongs to the book that closes now
        local w = stack[i] and stack[i].widget
        if w and w.nb_grid_items then w:onClose(true) end
    end
    if win then
        if win.workspace then require("apps/kos/windows").minimize(win) else win:close() end
    end
    require("apps/reader/readerui"):showReader(file, nil, nil, nil, function(ui)
        if not ui.doc_settings:has("page_browser_nb_rows") then -- one by one; two fingers together show more at once, and that is kept
            ui.doc_settings:saveSetting("page_browser_nb_rows", 1)
            ui.doc_settings:saveSetting("page_browser_nb_cols", 1)
        end
        UIManager:nextTick(function()
            if changed then ui:handleEvent(require("ui/event"):new("GotoPage", 1)) end
            ui.thumbnail:onShowPageBrowser()
        end)
    end)
end

return EntropyFrames
