--[[--
TexKeys: LaTeX keys and masih's own keys on UniOS's main keyboard (masih 2026-12-29: the system's keyboard turns into
the LaTeX keyboard, with LaTeX keys and personal keys; a personal key types its text into the field and puts the cursor
where typing goes on, e.g. \lim_{t \to \infty}() with the cursor inside the brackets).

Where: the page behind ⌥ then ⇧ (layer 3 of every layout), and the ∑ key in the keyboard's top row opens it directly.
The letter keys' places on that page take, in order: masih's own keys, then the LaTeX keys below. Holding a key shows
more of the same kind where a layout has popups.

Own keys: Q/keyboard/keys.tsv, one key a line:   label<TAB>text
    the cursor goes where {cursor} (or ‸) stands; without it, after the text. \n in a text is a new line.
    UniOS writes the file with masih's example the first time, if there is none.
The phone keyboard reads the same file (IntellijCommunityAndroid, page ∑ of the UniOS layouts).
Setting keyboard_tex_keys (on unless false).
]]
local TexKeys = {}

TexKeys.CURSOR = "‸"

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

--- A copy of a layout whose layer 3 holds `keys` ({label, text}) on the places of its letter (and digit) keys, in
-- reading order. The other layers and keys (shift, ⌥, 🌐, space ...) are left as they are; keys beyond the places
-- are left out. The layout itself is not changed (layouts are shared through require).
function TexKeys.apply(layout, keys)
    if type(layout) ~= "table" or type(layout.keys) ~= "table" then return layout end
    local copy = {}
    for k, v in pairs(layout) do copy[k] = v end
    copy.keys = {}
    local i = 0
    for r, row in ipairs(layout.keys) do
        local new_row = {}
        for k, v in pairs(row) do if type(k) ~= "number" then new_row[k] = v end end
        for c, cell in ipairs(row) do
            local new_cell = cell
            if type(cell) == "table" and (isLetterKey(cell) or (r == 1 and #layout.keys >= 5)) and cell[3] ~= nil then
                i = i + 1
                local key = keys[i]
                new_cell = {}
                for k, v in pairs(cell) do new_cell[k] = v end
                new_cell[3] = key and { key[2], label = key[1] } or " "
            end
            new_row[c] = new_cell
        end
        copy.keys[r] = new_row
    end
    copy._tex_keys = true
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
