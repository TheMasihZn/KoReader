-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
How much a sign tells, in bits: one measure for icons and for words (functions/infoSpace.function).

masih, 2026-12-26: "the only thing icon space and text space have in common is entropy … it shows how much information is
revealed … then we can see which way to carry the information is better at every moment, in the conditions of that moment."

There are N things a sign on this screen could stand for. Before one looks, the uncertainty is H = log2 N bits. The eye gets a
picture, of an icon or of a word, with noise; what is left is H(meaning | picture). The sign told the difference:

    told  = known * ( H(meaning) - H(meaning | picture) )            bits
    p(j | i) = exp( -|picture i - picture j|^2 / (2 NOISE^2) ) / sum  what the eye may take picture i for
    known = the chance that the reader knows this sign at all         an icon: (seen + 1) / (seen + 2), by Laplace's rule
                                                                      a word: 1; cut: 1 / how many words begin like that

An icon and a word are both pictures here, so the same formula holds for both; a word that is cut to "Docu…" can be
any word that begins so, and an icon at 12 dp looks like more other icons than at 24 dp. Nothing else is put in by hand but NOISE:
how unsure the eye is of one dp of ink at a glance. 1.5 is assumed, not measured with people.
]]

local InfoSpace = {}

InfoSpace.NOISE = 1.5

local log2 = function(x) return math.log(x) / math.log(2) end
local exp, sqrt = math.exp, math.sqrt

--- Pure: entropy in bits of numbers that are 0 or more; they need not add up to 1.
function InfoSpace.entropy(p)
    local sum, h = 0, 0
    for _, v in ipairs(p) do sum = sum + v end
    if sum <= 0 then return 0 end
    for _, v in ipairs(p) do if v > 0 then h = h - v / sum * log2(v / sum) end end
    return h
end

--- Pure: how different two pictures are: the ink (0 … 1) that is in one and not in the other, squared and added up.
-- A picture: { w = , h = , [1 … w*h] = ink of one square dp }. Different sizes: the rest counts as empty.
function InfoSpace.distance(a, b)
    local d = 0
    for y = 0, math.max(a.h, b.h) - 1 do
        for x = 0, math.max(a.w, b.w) - 1 do
            local p = x < a.w and y < a.h and a[y * a.w + x + 1] or 0
            local q = x < b.w and y < b.h and b[y * b.w + x + 1] or 0
            d = d + (p - q) * (p - q)
        end
    end
    return d
end

--- Pure: what sign i tells when it is known, from its distances to all signs of the screen (its own is 0). Bits, and the
-- number of the one it is taken for most easily with how likely that is.
function InfoSpace.told(distances, i, noise)
    noise = noise or InfoSpace.NOISE
    local p, sum = {}, 0
    for j, d in ipairs(distances) do p[j] = exp(-d / (2 * noise * noise)) sum = sum + p[j] end
    local other, most = nil, 0
    for j, v in ipairs(p) do if j ~= i and v / sum > most then other, most = j, v / sum end end
    return log2(#p) - InfoSpace.entropy(p), other, most
end

--- Pure: the chance that a sign is known that was seen `seen` times.
function InfoSpace.known(seen) return ((seen or 0) + 1) / ((seen or 0) + 2) end

--- Pure: the chance that a word is known of which only the beginning is seen: one of all words that begin so. list: the words that
-- stand on buttons. "Param…" can only be one, "P…" is any of many.
function InfoSpace.guessed(start, text, list)
    if start == text then return 1 end
    if start == "" then return 0 end
    start, text = start:lower(), text:lower()
    local n = 1
    for _, w in ipairs(list) do if w ~= text and w:sub(1, #start) == start then n = n + 1 end end
    return 1 / n
end

--- Pure: what an icon, a word, and both beside each other tell. icon, word: distances to the other signs. known_icon, known_word:
-- 0 … 1. Both: the pictures add up when both are known, else the one that is known tells alone.
function InfoSpace.compare(icon, word, i, known_icon, known_word, noise)
    local a, b = InfoSpace.told(icon, i, noise), InfoSpace.told(word, i, noise)
    local sum = {}
    for j = 1, #icon do sum[j] = icon[j] + word[j] end
    local ki, kw = known_icon, known_word
    return { icon = ki * a, word = kw * b, both = ki * kw * InfoSpace.told(sum, i, noise) + ki * (1 - kw) * a + (1 - ki) * kw * b }
end

--- Pure: the way that tells most. ways: { { name, bits, width }, … }; one that is within `near` bits of the best and narrower wins.
function InfoSpace.best(ways, near)
    local most, best = -1, nil
    for _, w in ipairs(ways) do most = math.max(most, w[2]) end
    for _, w in ipairs(ways) do
        if w[2] >= most - (near or 0.05) and (not best or w[3] < best[3]) then best = w end
    end
    return best and best[1], most
end

---------------------------------------------------------------- pictures, on the device

--- What was drawn on a white sheet as a picture in dp.
local function picture(bb, w, h)
    local Screen = require("device").screen
    local dp = math.max(1, Screen:scaleBySize(100) / 100)
    local out = { w = math.max(1, math.ceil(w / dp)), h = math.max(1, math.ceil(h / dp)) }
    for y = 0, out.h - 1 do
        for x = 0, out.w - 1 do
            local ink, n = 0, 0
            for py = math.floor(y * dp), math.min(h, math.floor((y + 1) * dp)) - 1 do
                for px = math.floor(x * dp), math.min(w, math.floor((x + 1) * dp)) - 1 do
                    ink, n = ink + 255 - bb:getPixel(px, py):getColor8().a, n + 1
                end
            end
            out[y * out.w + x + 1] = n > 0 and ink / n / 255 or 0
        end
    end
    return out
end

local kept, count = {}, 0
local function keep(key, make)
    if not kept[key] then
        if count > 600 then kept, count = {}, 0 end
        kept[key], count = make(), count + 1
    end
    return kept[key]
end

--- A word as it is seen on a button: size as for a font, cut at `width` pixels.
function InfoSpace.wordPicture(text, size, width)
    return keep(("w%s:%d:%d"):format(text, size, width or 0), function()
        local Blitbuffer = require("ffi/blitbuffer")
        local t = require("ui/widget/textwidget"):new{ text = text, face = require("ui/font"):getFace("cfont", size), max_width = width, padding = 0, fgcolor = Blitbuffer.COLOR_BLACK }
        local s = t:getSize()
        local bb = Blitbuffer.new(math.max(1, s.w), math.max(1, s.h), Blitbuffer.TYPE_BB8)
        bb:fill(Blitbuffer.COLOR_WHITE)
        t:paintTo(bb, 0, 0)
        local out = picture(bb, s.w, s.h)
        bb:free() t:free()
        return out
    end)
end

--- An icon file as it is seen `size` pixels large.
function InfoSpace.iconPicture(file, size)
    local a = require("libs/libkoreader-lfs").attributes(file) or {}
    return keep(("i%s:%s:%d"):format(file, a.modification or "", size), function()
        local Blitbuffer = require("ffi/blitbuffer")
        local bb = Blitbuffer.new(size, size, Blitbuffer.TYPE_BB8)
        bb:fill(Blitbuffer.COLOR_WHITE)
        local w = require("ui/widget/imagewidget"):new{ file = file, width = size, height = size, alpha = true, is_icon = true }
        w:paintTo(bb, 0, 0)
        w:free()
        local out = picture(bb, size, size)
        bb:free()
        return out
    end)
end

local function distances(pictures, i)
    local out = {}
    for j, p in ipairs(pictures) do out[j] = InfoSpace.distance(pictures[i], p) end
    return out
end

--- What an icon tells among others: files, the number of the one that is meant, pixels. Bits, H, the other it looks like, how likely.
function InfoSpace.icon(files, i, size)
    local pictures = {}
    for j, f in ipairs(files) do pictures[j] = InfoSpace.iconPicture(f, size) end
    local bits, other, chance = InfoSpace.told(distances(pictures, i), i)
    return bits, log2(#files), other, chance
end

-- How often each icon was seen: a tap on something with an icon counts for it. Kept for the reader, not sent anywhere.
local function seen() return G_reader_settings and G_reader_settings:readSetting("kos_icons_seen") or {} end
function InfoSpace.saw(file)
    local name = type(file) == "string" and file:match("([^/]+)%.svg$")
    if not name or not G_reader_settings then return end
    local all = seen()
    all[name] = math.min(1000, (all[name] or 0) + 1)
    G_reader_settings:saveSetting("kos_icons_seen", all)
end
function InfoSpace.seen(file) return seen()[file:match("([^/]+)%.svg$") or ""] or 0 end

InfoSpace.READABLE = 12 -- the smallest letters that are read without effort

--- How much of a word can be seen in `width` pixels: its beginning, or all of it.
local function visible(text, size, width)
    local TextWidget, face = require("ui/widget/textwidget"), require("ui/font"):getFace("cfont", size)
    local letters = require("util").splitToChars(text)
    local function fits(s)
        local t = TextWidget:new{ text = s, face = face, padding = 0 }
        local w = t:getSize().w
        t:free()
        return w <= width
    end
    if fits(text) then return text end
    for n = #letters - 1, 1, -1 do
        local start = table.concat(letters, "", 1, n)
        if fits(start .. "…") then return start end
    end
    return ""
end

local function vocabulary()
    local out = {}
    for i, r in ipairs(require("apps/kos/iconmeanings").rows()) do out[i] = r.text end
    return out
end

--- "icon", "word" or "both" (the beginning of the word, in READABLE letters) for number i, and nil when both fit in letters one can read. signs: { { text, file }, … } of the same
-- table; o: room (pixels for icon and word), icon (pixels), gap (between them).
function InfoSpace.choose(signs, i, o)
    local size, text = InfoSpace.READABLE, signs[i][1]
    local beside = o.room - o.icon - o.gap
    local short, long = visible(text, size, beside), visible(text, size, o.room)
    if short == text then return nil end
    if long == text then return "word" end
    if o.room <= o.icon + o.gap then return "icon" end
    local function all(make) local out = {} for j, s in ipairs(signs) do out[j] = make(s) end return distances(out, i) end
    local icons = all(function(s) return s[2] and InfoSpace.iconPicture(s[2], o.icon) or { w = 1, h = 1, 0 } end)
    local function words(width) return all(function(s) return InfoSpace.wordPicture(s[1], size, math.max(1, width)) end) end
    local ki, list = InfoSpace.known(InfoSpace.seen(signs[i][2])), vocabulary()
    local both = InfoSpace.compare(icons, words(beside), i, ki, InfoSpace.guessed(short, text, list)).both
    local alone = InfoSpace.compare(icons, words(o.room), i, ki, InfoSpace.guessed(long, text, list))
    return (InfoSpace.best{ { "both", both, o.room }, { "word", alone.word, o.room - 1 }, { "icon", alone.icon, o.icon } })
end

return InfoSpace
