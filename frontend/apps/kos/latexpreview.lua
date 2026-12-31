-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Live LaTeX preview while typing (UniOS).

Pure core (`LatexPreview.render`) + non-overlapping strip widget for InputDialog
(ARCHITECTURE.md, principle 6: rendered math takes its own dedicated line, never drawn
over the text being edited, and raw typed input is never altered).

Reuses the repo's existing compilers with zero duplication:
  * plugins/latexsymbols.koplugin/latexsym.lua  (math & electrical-circuit commands)
  * frontend/apps/kos/latexart.lua              (\frac, \sqrt, superscripts/subscripts, Greek)
]]

local LatexPreview = {}

local cached_latexsym
local cached_latexart

local function getLatexSym()
    if cached_latexsym ~= nil then return cached_latexsym or nil end
    local ok, mod = pcall(require, "latexsym")
    if not ok then
        ok, mod = pcall(dofile, "plugins/latexsymbols.koplugin/latexsym.lua")
    end
    cached_latexsym = (ok and type(mod) == "table" and mod.compile) and mod or false
    return cached_latexsym or nil
end

local function getLatexArt()
    if cached_latexart ~= nil then return cached_latexart or nil end
    local ok, mod = pcall(require, "apps/kos/latexart")
    if not ok then
        ok, mod = pcall(dofile, "frontend/apps/kos/latexart.lua")
    end
    cached_latexart = (ok and type(mod) == "table" and mod.unicode) and mod or false
    return cached_latexart or nil
end

--- Pure: returns true when `text` contains LaTeX-like markup worth previewing.
function LatexPreview.hasMarkup(text)
    if type(text) ~= "string" or text == "" then return false end
    return text:find("\\%a") ~= nil
        or text:find("%^") ~= nil
        or text:find("_[%w{]") ~= nil
        or text:find("%$[^%$]+%$") ~= nil
end

--- Pure: compiles `text` to a readable Unicode math preview as the user types.
-- Returns the rendered string if markup changed the text, or nil if plain text.
function LatexPreview.render(text)
    if not LatexPreview.hasMarkup(text) then return nil end
    local out = text
    local art = getLatexArt()
    local sym = getLatexSym()
    -- Run latexsym first for circuit/custom commands (e.g. \lineh[3]\resistance),
    -- while keeping structural commands (\frac, \sqrt, \dot, \ddot) for LatexArt.unicode.
    if sym then
        local ok, r = pcall(sym.compile, out)
        if ok and type(r) == "string" then out = r end
    end
    if art then
        local ok, r = pcall(art.unicode, out)
        if ok and type(r) == "string" then out = r end
    end
    if out == text then return nil end
    return out
end

--- Whether the live preview strip is enabled in settings (default: true).
function LatexPreview.enabled()
    return not G_reader_settings or G_reader_settings:nilOrTrue("kos_latex_live_preview")
end

--- Builds a single non-overlapping preview strip widget for InputDialog.
-- Returns `strip_widget, update_fn(text)` so InputDialog can update it on every keystroke.
function LatexPreview.createStrip(width, initial_text, dialog)
    local Blitbuffer = require("ffi/blitbuffer")
    local Font = require("ui/font")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local Size = require("ui/size")
    local TextWidget = require("ui/widget/textwidget")
    local UIManager = require("ui/uimanager")

    local pad = Size.padding.small
    local bw = Size.border.thin
    local face = Font:getFace("infont", 16)
    local placeholder = "" -- a name for a folder needs no formula: nothing is said until there is one

    local function formatLine(src)
        local rendered = LatexPreview.render(src)
        if rendered and rendered ~= "" then
            -- Collapse newlines so the dedicated 1-line strip never jumps height mid-typing
            return "∑ " .. rendered:gsub("%s*\r?\n%s*", "  ")
        end
        return placeholder
    end

    local inner_w = math.max(1, width - 2 * pad - 2 * bw)
    local tw = TextWidget:new{
        text = formatLine(initial_text or ""),
        face = face,
        padding = 0,
        max_width = inner_w,
        fgcolor = LatexPreview.render(initial_text or "") and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_DARK_GRAY,
    }
    local line_h = tw:getSize().h
    local total_h = line_h + 2 * pad + 2 * bw
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local strip = FrameContainer:new{
        width = width,
        height = total_h,
        padding = pad,
        margin = 0,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        LeftContainer:new{
            dimen = Geom:new{ w = inner_w, h = line_h },
            tw,
        },
    }

    local last_src = initial_text or ""
    local function update(text)
        text = text or ""
        if text == last_src then return end
        last_src = text
        local rendered = LatexPreview.render(text)
        tw.fgcolor = rendered and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_DARK_GRAY
        tw:setText(formatLine(text))
        if dialog then
            UIManager:setDirty(dialog, "ui", strip.dimen)
        end
    end

    return strip, update
end

return LatexPreview
