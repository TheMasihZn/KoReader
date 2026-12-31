-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
TexKeys: LaTeX keys and masih's own keys on UniOS's main keyboard (masih 2026-12-29: the system's keyboard turns into
the LaTeX keyboard, with LaTeX keys and personal keys; a personal key types its text into the field and puts the cursor
where typing goes on, e.g. \lim_{t \to \infty}() with the cursor inside the brackets).

Where: a page of their own, shown while the ∑ key in the keyboard's top row is on (built from a copy of layer 3 of the
layout); the keyboard's own ⌥ and ⌥⇧ pages stay exactly as they were (the build thread: they hold √ ∏ ∮ ℕ ... ).
The letter keys' places on that page take, in order: masih's own keys, then the LaTeX keys below. Holding a key shows
more of the same kind where a layout has popups.

Own keys: made with the + key on that page (name, text, a button for the cursor's place); holding an own key changes or
removes it. They are kept in Q/keyboard/keys.tsv, one key a line:   label<TAB>text
    the cursor goes where {cursor} (or ‸) stands; without it, after the text. \n in a text is a new line.
    UniOS writes the file with masih's example the first time, if there is none.
The phone keyboard reads the same file (IntellijCommunityAndroid, page ∑ of the UniOS layouts).
Setting keyboard_tex_keys (on unless false).
]]
local TexKeys = {}

TexKeys.CURSOR = "‸"
TexKeys.ADD = "\1texkey+" -- the text of the + key (never typed): it opens the editor for a new own key

--- label, text ("‸" = where the cursor goes). Labels are what the LaTeX shows as.
TexKeys.DEFAULT = {
    { "x²", "^{‸}" }, { "xₙ", "_{‸}" }, { "a⁄b", "\\frac{‸}{}" }, { "√", "\\sqrt{‸}" }, { "∑", "\\sum_{‸}^{}" },
    { "∫", "\\int_{‸}^{}" }, { "lim", "\\lim_{‸ \\to }" }, { "∞", "\\infty " }, { "→", "\\to " }, { "∂", "\\partial " },
    { "α", "\\alpha " }, { "β", "\\beta " }, { "γ", "\\gamma " }, { "δ", "\\delta " }, { "θ", "\\theta " },
    { "λ", "\\lambda " }, { "μ", "\\mu " }, { "π", "\\pi " }, { "σ", "\\sigma " }, { "ω", "\\omega " },
    { "≤", "\\leq " }, { "≥", "\\geq " }, { "≠", "\\neq " }, { "≈", "\\approx " }, { "±", "\\pm " },
    { "×", "\\times " }, { "·", "\\cdot " }, { "∈", "\\in " }, { "∀", "\\forall " }, { "∃", "\\exists " },
    { "( )", "\\left(‸\\right)" }, { "{ }", "\\{‸\\}" }, { "∇", "\\nabla " }, { "Δ", "\\Delta " }, { "ℝ", "\\mathbb{R}" },
    { "v⃗", "\\vec{‸}" }, { "x̂", "\\hat{‸}" }, { "Σ", "\\Sigma " }, { "Ω", "\\Omega " }, { "⇒", "\\Rightarrow " },
}

TexKeys.EXAMPLE = "# masih's own keys: label<TAB>text; {cursor} is where the cursor goes, \\n a new line.\n"
    .. "lim t→∞\t\\lim_{t \\to \\infty}({cursor})\n"

---------------------------------------------------------------- pure

--- A key's text -> what is typed and how many characters the cursor then goes back.
function TexKeys.split(text)
    text = tostring(text or ""):gsub("{cursor}", TexKeys.CURSOR)
    local at = text:find(TexKeys.CURSOR, 1, true)
    if not at then return text, 0 end
    local before, after = text:sub(1, at - 1), text:sub(at + #TexKeys.CURSOR):gsub(TexKeys.CURSOR, "")
    local n = 0
    for _ in after:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
    return before .. after, n
end

--- Parses keys.tsv -> list of { label, text } (text keeps its cursor mark).
function TexKeys.parse(s)
    local out = {}
    for line in tostring(s or ""):gmatch("[^\n]+") do
        if line:sub(1, 1) ~= "#" then
            local label, text = line:match("^([^\t]+)\t(.+)$")
            if label then
                text = text:gsub("\r$", ""):gsub("\\n", "\n"):gsub("{cursor}", TexKeys.CURSOR)
                out[#out + 1] = { label, text }
            end
        end
    end
    return out
end

local function isLetterKey(cell)
    -- the letter keys of a layout: their second layer (lower case) is one letter, or a popup table led by one
    local lower = cell and cell[2]
    local c = type(lower) == "table" and lower[1] or lower
    if type(c) ~= "string" then return false end
    local n = 0
    for _ in c:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
    return n == 1 and not c:match("^[%s%p%d]$")
end

--- A copy of a layout whose layer 3 holds page `page` (default 1) of `keys` ({label, text}) on the places of its
-- letter (and digit) keys, in reading order; the last place is +. copy._tex_pages = how many pages the keys fill. The other layers and keys (shift, ⌥, 🌐, space ...) are left as they are; keys beyond the places
-- are left out. The layout itself is not changed (layouts are shared through require).
function TexKeys.apply(layout, keys, page)
    if type(layout) ~= "table" or type(layout.keys) ~= "table" then return layout end
    local copy = {}
    for k, v in pairs(layout) do copy[k] = v end
    copy.keys = {}
    local function isPlace(r, cell)
        return type(cell) == "table" and (isLetterKey(cell) or (r == 1 and #layout.keys >= 5)) and cell[3] ~= nil
    end
    local places = 0
    for r, row in ipairs(layout.keys) do
        for _, cell in ipairs(row) do if isPlace(r, cell) then places = places + 1 end end
    end
    -- pages: every page has places - 1 keys and + last, so no key is ever pushed off (⇧ on the ∑ page turns it)
    local per = math.max(1, places - 1)
    local pages = math.max(1, math.ceil(#keys / per))
    page = math.max(1, math.min(tonumber(page) or 1, pages))
    local i = 0
    for r, row in ipairs(layout.keys) do
        local new_row = {}
        for k, v in pairs(row) do if type(k) ~= "number" then new_row[k] = v end end
        for c, cell in ipairs(row) do
            local new_cell = cell
            if isPlace(r, cell) then
                i = i + 1
                local key = i < places and keys[(page - 1) * per + i] or nil
                if i == places then key = { "+", TexKeys.ADD } end -- the last place: a new own key
                new_cell = {}
                for k, v in pairs(cell) do new_cell[k] = v end
                new_cell[3] = key and { key[2], label = key[1] } or " "
            end
            new_row[c] = new_cell
        end
        copy.keys[r] = new_row
    end
    copy._tex_keys = true
    copy._tex_pages, copy._tex_page = pages, page
    return copy
end

---------------------------------------------------------------- files and settings

local function qRoot()
    local ok, Q = pcall(require, "apps/kos/qfractal")
    if ok and Q.here then return Q.here() end
    return (G_reader_settings and G_reader_settings:readSetting("q_root")) or "/sdcard/Q"
end

function TexKeys.file() return qRoot() .. "/keyboard/keys.tsv" end

function TexKeys.on()
    return not (G_reader_settings and G_reader_settings:isFalse("keyboard_tex_keys"))
end

--- keys.tsv's text for a list of own keys, keeping the comment lines of `old` (the file as it was) on top.
function TexKeys.serialize(own, old)
    local out = {}
    for line in tostring(old or TexKeys.EXAMPLE):gmatch("[^\n]+") do
        if line:sub(1, 1) == "#" then out[#out + 1] = line end
    end
    for _, k in ipairs(own) do
        local label = tostring(k[1]):gsub("[\t\n]", " ")
        local text = tostring(k[2]):gsub("\t", " "):gsub("\n", "\\n"):gsub(TexKeys.CURSOR, "{cursor}")
        if label ~= "" and text ~= "" then out[#out + 1] = label .. "\t" .. text end
    end
    return table.concat(out, "\n") .. "\n"
end

--- `own` with the key at `index` set to {label, text} (index nil: added at the end; label or text empty: removed).
function TexKeys.edit(own, index, label, text)
    local out = {}
    for i, k in ipairs(own) do if i ~= index then out[#out + 1] = k end end
    if label and label ~= "" and text and text ~= "" then
        table.insert(out, index and math.min(index, #out + 1) or #out + 1, { label, text })
    end
    return out
end

---------------------------------------------------------------- files and settings (below)

--- masih's own keys as they are in the file (the example when there is no file).
function TexKeys.own()
    local f = io.open(TexKeys.file(), "rb")
    if not f then return TexKeys.parse(TexKeys.EXAMPLE), nil end
    local s = f:read("*a")
    f:close()
    return TexKeys.parse(s), s
end

--- Where {label, text} is among the own keys, or nil (a LaTeX key).
function TexKeys.ownIndex(label, text)
    for i, k in ipairs((TexKeys.own())) do
        if k[1] == label and k[2] == text then return i end
    end
end

--- Writes the own keys; true when written.
function TexKeys.save(own)
    local _, old = TexKeys.own()
    local path = TexKeys.file()
    local dir = path:match("^(.*)/[^/]*$")
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if ok and dir and lfs.attributes(dir, "mode") ~= "directory" then
        local ok_u, util = pcall(require, "util")
        if ok_u and util.makePath then util.makePath(dir) end
    end
    local tmp = path .. ".new"
    local w = io.open(tmp, "wb")
    if not w then return false end
    w:write(TexKeys.serialize(own, old))
    w:close()
    return os.rename(tmp, path) and true or false
end

--- masih's keys then the LaTeX keys. Writes the example file once if there is none.
function TexKeys.keys()
    local path = TexKeys.file()
    local f = io.open(path, "rb")
    local own = {}
    if f then
        own = TexKeys.parse(f:read("*a"))
        f:close()
    else
        local dir = path:match("^(.*)/[^/]*$")
        local ok, lfs = pcall(require, "libs/libkoreader-lfs")
        if ok and dir and lfs.attributes(dir, "mode") == "directory" then
            local w = io.open(path, "wb")
            if w then w:write(TexKeys.EXAMPLE) w:close() end
        end
        own = TexKeys.parse(TexKeys.EXAMPLE)
    end
    local out = {}
    for _, k in ipairs(own) do out[#out + 1] = k end
    for _, k in ipairs(TexKeys.DEFAULT) do out[#out + 1] = k end
    return out
end

return TexKeys
