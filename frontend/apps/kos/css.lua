--[[--
CSS parser, cascade, and style/layout resolver for KOReader OS.

Pure Lua (Lua 5.1-5.4 / LuaJIT), zero UI dependencies, 100% testable without KOReader.
Supports:
  * Selectors: tag, .class, #id, compound (button.pill.active), descendant (#search .item),
    comma-separated selector lists, pseudo-states (:active, :focus, :disabled, :hover), :root.
  * CSS custom properties (--var) and var(--var, fallback) resolution.
  * Full CSS specificity (id, class/pseudo, tag), source order, and !important.
  * Shorthands: padding, margin, border, border-radius, background.
  * Units: dp, px, sp, pt, %, em, rem, unitless.
  * Colors: #rgb, #rrggbb, rgb(), rgba(), named colors -> { r, g, b, a, gray8, transparent }.
  * Box & flex properties: display, flex-direction, justify-content, align-items, gap,
    width, height, min/max-width, min/max-height, padding-*, margin-*, border-*, border-radius,
    background-color, color, font-size, font-weight, font-family, text-align, flex-grow, opacity.

User stylesheets in <Q>/kos/user.css override the built-in default stylesheet cleanly.
]]

local CSS = {}

---------------------------------------------------------------------------
-- Built-in default KOReader OS stylesheet
---------------------------------------------------------------------------

CSS.DEFAULT_STYLESHEET = [[
:root {
  --bg: #ffffff;
  --surface: #f2f2f5;
  --surface-alt: #e8e8ee;
  --text: #141418;
  --muted: #686872;
  --border: #c8c8d0;
  --border-strong: #888894;
  --accent: #1c1c22;
  --accent-text: #ffffff;
  --radius-sm: 8dp;
  --radius-md: 14dp;
  --radius-pill: 20dp;
}

/* Home screen search pill — compact, centered, never stretches across unfolded Fold */
.search-bar {
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: flex-start;
  width: 100%;
  max-width: 440dp;
  height: 38dp;
  padding: 6dp 14dp;
  gap: 8dp;
  background: var(--surface);
  border: 1dp solid var(--border);
  border-radius: var(--radius-pill);
  color: var(--muted);
  font-size: 14sp;
}

.search-bar .search-icon {
  color: var(--muted);
  font-size: 14sp;
}

.search-bar .search-placeholder {
  color: var(--muted);
  font-size: 14sp;
  flex-grow: 1;
}

/* Spotlight-style Search dialog container */
#search-dialog {
  width: 92%;
  max-width: 460dp;
  padding: 10dp 12dp;
  background: var(--bg);
  border: 1dp solid var(--border);
  border-radius: var(--radius-md);
  font-size: 15sp;
}

.dialog {
  width: 88%;
  max-width: 460dp;
  padding: 10dp 12dp;
  background: var(--bg);
  border: 1dp solid var(--border);
  border-radius: var(--radius-md);
}

.result-item {
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: space-between;
  padding: 8dp 12dp;
  background: var(--bg);
  border-bottom: 1dp solid var(--surface-alt);
  color: var(--text);
  font-size: 15sp;
}

.result-meta {
  color: var(--muted);
  font-size: 12sp;
}

/* Reusable buttons, chips, and Android-style toggle tiles */
.btn {
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: center;
  padding: 6dp 14dp;
  background: var(--surface);
  border: 1dp solid var(--border);
  border-radius: var(--radius-sm);
  color: var(--text);
  font-size: 14sp;
}

.btn.primary {
  background: var(--accent);
  border-color: var(--accent);
  color: var(--accent-text);
  font-weight: bold;
}

.chip {
  padding: 4dp 10dp;
  background: var(--surface);
  border: 1dp solid var(--border);
  border-radius: var(--radius-pill);
  color: var(--text);
  font-size: 13sp;
}

.tile {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  padding: 8dp 10dp;
  gap: 3dp;
  background: var(--surface);
  border: 1dp solid var(--border);
  border-radius: var(--radius-md);
  color: var(--text);
  font-size: 14sp;
}

.tile.active {
  background: var(--accent);
  border-color: var(--accent);
  color: var(--accent-text);
  font-weight: bold;
}

.latex-preview {
  padding: 5dp 12dp;
  background: var(--surface);
  border: 1dp solid var(--surface-alt);
  color: var(--text);
  font-size: 14sp;
  font-family: mono;
}
]]

---------------------------------------------------------------------------
-- String helpers
---------------------------------------------------------------------------

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function splitWs(s)
    local out = {}
    for tok in (s or ""):gmatch("%S+") do out[#out + 1] = tok end
    return out
end

---------------------------------------------------------------------------
-- Colors
---------------------------------------------------------------------------

local NAMED_COLORS = {
    black       = { 0, 0, 0, 1 },
    white       = { 255, 255, 255, 1 },
    gray        = { 128, 128, 128, 1 },
    grey        = { 128, 128, 128, 1 },
    lightgray   = { 211, 211, 211, 1 },
    lightgrey   = { 211, 211, 211, 1 },
    darkgray    = { 80, 80, 80, 1 },
    darkgrey    = { 80, 80, 80, 1 },
    silver      = { 192, 192, 192, 1 },
    red         = { 220, 38, 38, 1 },
    green       = { 22, 163, 74, 1 },
    blue        = { 37, 99, 235, 1 },
    transparent = { 255, 255, 255, 0 },
}

local function makeColor(r, g, b, a)
    r = math.max(0, math.min(255, math.floor(r + 0.5)))
    g = math.max(0, math.min(255, math.floor(g + 0.5)))
    b = math.max(0, math.min(255, math.floor(b + 0.5)))
    a = math.max(0, math.min(1, a or 1))
    -- Blend onto white for e-ink/grayscale blitbuffer convenience
    local br = r * a + 255 * (1 - a)
    local bg = g * a + 255 * (1 - a)
    local bb = b * a + 255 * (1 - a)
    local gray8 = math.max(0, math.min(255, math.floor(0.299 * br + 0.587 * bg + 0.114 * bb + 0.5)))
    return { r = r, g = g, b = b, a = a, gray8 = gray8, transparent = (a == 0) }
end

function CSS.parseColor(raw)
    if type(raw) == "table" and raw.gray8 ~= nil then return raw end
    if type(raw) ~= "string" then return nil end
    local s = trim(raw):lower()
    if NAMED_COLORS[s] then
        local c = NAMED_COLORS[s]
        return makeColor(c[1], c[2], c[3], c[4])
    end
    local h6 = s:match("^#(%x%x%x%x%x%x)$")
    if h6 then
        return makeColor(tonumber(h6:sub(1, 2), 16), tonumber(h6:sub(3, 4), 16), tonumber(h6:sub(5, 6), 16), 1)
    end
    local h3 = s:match("^#(%x%x%x)$")
    if h3 then
        local r = tonumber(h3:sub(1, 1) .. h3:sub(1, 1), 16)
        local g = tonumber(h3:sub(2, 2) .. h3:sub(2, 2), 16)
        local b = tonumber(h3:sub(3, 3) .. h3:sub(3, 3), 16)
        return makeColor(r, g, b, 1)
    end
    local r, g, b, a = s:match("^rgba%s*%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*,%s*([%d%.]+)%s*%)$")
    if r then return makeColor(tonumber(r), tonumber(g), tonumber(b), tonumber(a)) end
    r, g, b = s:match("^rgb%s*%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*%)$")
    if r then return makeColor(tonumber(r), tonumber(g), tonumber(b), 1) end
    return nil
end

---------------------------------------------------------------------------
-- Length / unit parsing & resolution
---------------------------------------------------------------------------

function CSS.parseLength(raw)
    if type(raw) == "number" then return { value = raw, unit = "dp" } end
    if type(raw) ~= "string" then return nil end
    local s = trim(raw):lower()
    if s == "auto" or s == "none" then return { keyword = s } end
    if s == "0" then return { value = 0, unit = "px" } end
    local num, unit = s:match("^([%-+]?%d*%.?%d+)(%a*%%?)$")
    if not num then return nil end
    return { value = tonumber(num), unit = (unit ~= "" and unit) or "px" }
end

--- Resolves a parsed length (or raw string) to integer pixels.
-- `env` = { scale = fn(dp)->px, parent_px = number, font_px = number, root_font_px = number }
function CSS.resolveLength(len, env)
    if len == nil then return nil end
    if type(len) == "string" or type(len) == "number" then len = CSS.parseLength(len) end
    if not len or len.keyword then return nil end
    env = env or {}
    local scale = env.scale or function(dp) return dp end
    local u, v = len.unit, len.value
    if u == "px" then
        return math.floor(v + 0.5)
    elseif u == "dp" or u == "sp" or u == "pt" then
        return math.floor(scale(v) + 0.5)
    elseif u == "%" then
        if not env.parent_px then return nil end
        return math.floor(env.parent_px * (v / 100) + 0.5)
    elseif u == "em" then
        local f = env.font_px or scale(16)
        return math.floor(f * v + 0.5)
    elseif u == "rem" then
        local f = env.root_font_px or scale(16)
        return math.floor(f * v + 0.5)
    end
    return math.floor(v + 0.5)
end

---------------------------------------------------------------------------
-- Selector parser & matching
---------------------------------------------------------------------------

local function parseSimpleSelector(part)
    local sel = { tag = nil, id = nil, classes = {}, pseudos = {} }
    local i, n = 1, #part
    while i <= n do
        local c = part:sub(i, i)
        if c == "#" then
            local name, nxt = part:match("^#([%w_%-]+)()", i)
            if not name then return nil end
            sel.id = name
            i = nxt
        elseif c == "." then
            local name, nxt = part:match("^%.([%w_%-]+)()", i)
            if not name then return nil end
            sel.classes[#sel.classes + 1] = name
            i = nxt
        elseif c == ":" then
            local name, nxt = part:match("^:([%w_%-]+)()", i)
            if not name then return nil end
            sel.pseudos[#sel.pseudos + 1] = name
            i = nxt
        elseif c == "*" then
            sel.universal = true
            i = i + 1
        else
            local name, nxt = part:match("^([%w_%-]+)()", i)
            if not name then return nil end
            sel.tag = name:lower()
            i = nxt
        end
    end
    return sel
end

local function parseSelector(raw)
    local parts = splitWs(raw)
    if #parts == 0 then return nil end
    local chain = {}
    local spec_id, spec_cls, spec_tag = 0, 0, 0
    for _, p in ipairs(parts) do
        local s = parseSimpleSelector(p)
        if not s then return nil end
        chain[#chain + 1] = s
        if s.id then spec_id = spec_id + 1 end
        spec_cls = spec_cls + #s.classes + #s.pseudos
        if s.tag then spec_tag = spec_tag + 1 end
    end
    return {
        raw = raw,
        chain = chain,
        specificity = spec_id * 10000 + spec_cls * 100 + spec_tag,
    }
end

local function matchesSimple(sel, el)
    if sel.tag and (el.tag or ""):lower() ~= sel.tag then return false end
    if sel.id and el.id ~= sel.id then return false end
    for _, cls in ipairs(sel.classes) do
        if not (el.class_set and el.class_set[cls]) then return false end
    end
    for _, ps in ipairs(sel.pseudos) do
        if ps == "root" then
            if not el.is_root then return false end
        elseif not (el.state and el.state[ps]) then
            return false
        end
    end
    return true
end

local function matchesChain(selector, el, ancestors)
    local chain = selector.chain
    local k = #chain
    if not matchesSimple(chain[k], el) then return false end
    if k == 1 then return true end
    -- Walk ancestors from nearest parent outward
    local anc_idx = ancestors and #ancestors or 0
    local sel_idx = k - 1
    while sel_idx >= 1 do
        local found = false
        while anc_idx >= 1 do
            if matchesSimple(chain[sel_idx], ancestors[anc_idx]) then
                found = true
                anc_idx = anc_idx - 1
                break
            end
            anc_idx = anc_idx - 1
        end
        if not found then return false end
        sel_idx = sel_idx - 1
    end
    return true
end

---------------------------------------------------------------------------
-- Declaration & shorthand expansion
---------------------------------------------------------------------------

local function expandFourBox(prefix, raw)
    local p = splitWs(raw)
    if #p == 1 then
        return { [prefix .. "-top"] = p[1], [prefix .. "-right"] = p[1], [prefix .. "-bottom"] = p[1], [prefix .. "-left"] = p[1] }
    elseif #p == 2 then
        return { [prefix .. "-top"] = p[1], [prefix .. "-right"] = p[2], [prefix .. "-bottom"] = p[1], [prefix .. "-left"] = p[2] }
    elseif #p == 3 then
        return { [prefix .. "-top"] = p[1], [prefix .. "-right"] = p[2], [prefix .. "-bottom"] = p[3], [prefix .. "-left"] = p[2] }
    elseif #p >= 4 then
        return { [prefix .. "-top"] = p[1], [prefix .. "-right"] = p[2], [prefix .. "-bottom"] = p[3], [prefix .. "-left"] = p[4] }
    end
    return {}
end

local function expandDecl(prop, val)
    prop = trim(prop):lower()
    val = trim(val)
    if prop == "padding" or prop == "margin" then
        return expandFourBox(prop, val)
    elseif prop == "background" then
        return { ["background-color"] = val }
    elseif prop == "border" or prop == "border-bottom" or prop == "border-top" then
        local out = {}
        local parts = splitWs(val)
        for _, tok in ipairs(parts) do
            if tok == "none" then
                out["border-width"] = "0"
            elseif tok == "solid" or tok == "dashed" or tok == "dotted" then
                out["border-style"] = tok
            elseif CSS.parseLength(tok) and tok:match("^%d") then
                out["border-width"] = tok
            else
                out["border-color"] = tok
            end
        end
        if prop == "border-bottom" then out["border-side"] = "bottom" end
        return out
    end
    return { [prop] = val }
end

---------------------------------------------------------------------------
-- Stylesheet parser
---------------------------------------------------------------------------

local function stripComments(src)
    return (src:gsub("/%*.-%*/", ""))
end

--- Parses a CSS string into a stylesheet `{ rules = {...}, vars = {...} }`.
-- Optionally merges onto `base_sheet` (for layering user.css over default.css).
function CSS.parse(src, base_sheet)
    local rules = {}
    local vars = {}
    local order = 0
    if base_sheet then
        for i, r in ipairs(base_sheet.rules or {}) do rules[i] = r; order = r.order end
        for k, v in pairs(base_sheet.vars or {}) do vars[k] = v end
    end

    local clean = stripComments(src or "")
    for sel_block, body in clean:gmatch("([^{}]+)%s*{([^{}]*)}") do
        local selectors = {}
        local is_root_only = false
        for raw_sel in sel_block:gmatch("[^,]+") do
            local s = trim(raw_sel)
            if s ~= "" then
                if s == ":root" then is_root_only = true end
                local parsed = parseSelector(s)
                if parsed then selectors[#selectors + 1] = parsed end
            end
        end

        local decls = {}
        for item in body:gmatch("[^;]+") do
            local prop, val = item:match("^%s*([%w_%-]+)%s*:%s*(.-)%s*$")
            if prop and val and val ~= "" then
                local important = false
                local v_clean = val:gsub("%s*!important%s*$", function() important = true; return "" end)
                v_clean = trim(v_clean)
                if prop:sub(1, 2) == "--" then
                    if is_root_only then vars[prop] = v_clean end
                    decls[#decls + 1] = { prop = prop, val = v_clean, important = important }
                else
                    for k, v in pairs(expandDecl(prop, v_clean)) do
                        decls[#decls + 1] = { prop = k, val = v, important = important }
                    end
                end
            end
        end

        for _, sel in ipairs(selectors) do
            order = order + 1
            rules[#rules + 1] = {
                selector = sel,
                decls = decls,
                order = order,
            }
        end
    end

    return { rules = rules, vars = vars }
end

---------------------------------------------------------------------------
-- var(--name, fallback) substitution & cascade computation
---------------------------------------------------------------------------

local function resolveVars(val, vars, depth)
    if type(val) ~= "string" or not val:find("var(", 1, true) then return val end
    depth = depth or 0
    if depth > 6 then return val end
    local replaced = val:gsub("var%s*%(%s*(%-%-[%w_%-]+)%s*,?%s*([^%)]*)%)", function(name, fallback)
        local v = vars[name]
        if v ~= nil and v ~= "" then
            return resolveVars(v, vars, depth + 1)
        end
        return trim(fallback or "")
    end)
    return replaced
end

local function normalizeElement(el)
    if el._normalized then return el end
    local class_set = {}
    if type(el.class) == "string" then
        for c in el.class:gmatch("%S+") do class_set[c] = true end
    elseif type(el.classes) == "table" then
        for _, c in ipairs(el.classes) do class_set[c] = true end
    end
    el.class_set = class_set
    el.state = el.state or {}
    el._normalized = true
    return el
end

--- Computes the cascaded style table for `el` (with optional `ancestors` list and `inline` table).
function CSS.compute(sheet, el, ancestors, inline)
    normalizeElement(el)
    if ancestors then
        for _, a in ipairs(ancestors) do normalizeElement(a) end
    end

    local vars = {}
    for k, v in pairs(sheet.vars or {}) do vars[k] = v end

    -- Collect matched rules sorted by (specificity, order)
    local matched = {}
    for _, rule in ipairs(sheet.rules or {}) do
        if matchesChain(rule.selector, el, ancestors) then
            matched[#matched + 1] = rule
        end
    end
    table.sort(matched, function(a, b)
        if a.selector.specificity ~= b.selector.specificity then
            return a.selector.specificity < b.selector.specificity
        end
        return a.order < b.order
    end)

    local raw = {}
    local imp = {}
    local function applyDecl(prop, val, is_imp)
        if prop:sub(1, 2) == "--" then
            vars[prop] = val
            return
        end
        if imp[prop] and not is_imp then return end
        raw[prop] = val
        if is_imp then imp[prop] = true end
    end

    for _, rule in ipairs(matched) do
        for _, d in ipairs(rule.decls) do
            applyDecl(d.prop, d.val, d.important)
        end
    end
    -- Inline styles beat non-!important stylesheet rules
    if type(inline) == "table" then
        for k, v in pairs(inline) do
            for ek, ev in pairs(expandDecl(k, tostring(v))) do
                applyDecl(ek, ev, false)
            end
        end
    elseif type(inline) == "string" then
        for item in inline:gmatch("[^;]+") do
            local prop, val = item:match("^%s*([%w_%-]+)%s*:%s*(.-)%s*$")
            if prop and val then
                for ek, ev in pairs(expandDecl(prop, val)) do
                    applyDecl(ek, ev, false)
                end
            end
        end
    end

    -- Resolve var(...) references
    local out = {}
    for k, v in pairs(raw) do
        out[k] = resolveVars(v, vars)
    end
    return out
end

--- Resolves numeric box metrics (pixels) and colors from a computed CSS style table.
function CSS.box(style, env)
    env = env or {}
    local scale = env.scale or function(dp) return dp end
    local w_env = { scale = scale, parent_px = env.parent_w, font_px = env.font_px, root_font_px = env.root_font_px }
    local h_env = { scale = scale, parent_px = env.parent_h, font_px = env.font_px, root_font_px = env.root_font_px }

    local font_size_sp
    if style["font-size"] then
        local fl = CSS.parseLength(style["font-size"])
        if fl and fl.value then font_size_sp = fl.value end
    end

    local width = CSS.resolveLength(style.width, w_env)
    local min_w = CSS.resolveLength(style["min-width"], w_env)
    local max_w = CSS.resolveLength(style["max-width"], w_env)
    if width and max_w then width = math.min(width, max_w) end
    if width and min_w then width = math.max(width, min_w) end
    if not width and max_w and env.parent_w then width = math.min(env.parent_w, max_w) end

    local height = CSS.resolveLength(style.height, h_env)
    local min_h = CSS.resolveLength(style["min-height"], h_env)
    local max_h = CSS.resolveLength(style["max-height"], h_env)
    if height and max_h then height = math.min(height, max_h) end
    if height and min_h then height = math.max(height, min_h) end

    return {
        display = style.display or "block",
        flex_direction = style["flex-direction"] or "column",
        justify_content = style["justify-content"] or "flex-start",
        align_items = style["align-items"] or "flex-start",
        flex_grow = tonumber(style["flex-grow"]) or 0,
        width = width,
        min_width = min_w,
        max_width = max_w,
        height = height,
        min_height = min_h,
        max_height = max_h,
        gap = CSS.resolveLength(style.gap, w_env) or 0,
        padding_top = CSS.resolveLength(style["padding-top"], h_env) or 0,
        padding_right = CSS.resolveLength(style["padding-right"], w_env) or 0,
        padding_bottom = CSS.resolveLength(style["padding-bottom"], h_env) or 0,
        padding_left = CSS.resolveLength(style["padding-left"], w_env) or 0,
        margin_top = CSS.resolveLength(style["margin-top"], h_env) or 0,
        margin_right = CSS.resolveLength(style["margin-right"], w_env) or 0,
        margin_bottom = CSS.resolveLength(style["margin-bottom"], h_env) or 0,
        margin_left = CSS.resolveLength(style["margin-left"], w_env) or 0,
        border_width = CSS.resolveLength(style["border-width"], w_env) or 0,
        border_radius = CSS.resolveLength(style["border-radius"], w_env) or 0,
        bg = CSS.parseColor(style["background-color"]),
        color = CSS.parseColor(style.color),
        border_color = CSS.parseColor(style["border-color"]),
        font_size_sp = font_size_sp,
        font_bold = (style["font-weight"] == "bold" or (tonumber(style["font-weight"]) or 0) >= 600),
        font_family = style["font-family"] or "sans",
        text_align = style["text-align"] or "left",
    }
end

return CSS
