-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A theme is a list of colours and nothing else (masih, 2026-12-29; functions/themeColors.function): one for the background and
one for primary, secondary, tertiary. Every control and every screen takes its colours from the chosen one; what is not in the
list (cards, lines, grey text) is made out of the background. Black or white text follows from it too.

    Theme.COLORS                          the colours there are: { { "background", "Background" }, … }; one more line here is one more colour
    Theme.THEMES                          the built-in themes; the first dark and the first light one are the defaults
    Theme.list()                          all themes, the user's own last: { id =, name =, colors = { background = "#rrggbb", … }, own =, changed = }
    Theme.current([dark])                 the one that is used, by night or by day
    Theme.choose(id)                      uses it; a theme with a light background switches the night look off, a dark one on
    Theme.setColor(id, key, "#rrggbb")    Theme.reset(id)    Theme.add(name)    Theme.remove(id)
    Theme.shown(dark)                     what is painted, { r, g, b }: background, top, middle, primary, secondary, tertiary
    Theme.publish()                       <data>/settings/theme.json, for the web programs and Android's own screens
Kept in the setting kos_colors = { dark = id, light = id, own = { { id =, name =, colors = } }, changed = { id = { key = "#rrggbb" } } }.

Besides, one default for sizes for everything, and any app may override parts of it.

    Theme.default()                       -> the default theme table
    Theme.forApp("name")                  -> default merged with that app's overrides (a table with .face ready to use)
    Theme.set(name, key, value)           -> override one value for one app ("default" changes the default)
    Theme.clear(name, key)                -> remove an override (back to the default)
    Theme.saveAs("night") / Theme.use("night") / Theme.names()     named themes, switch or share
    Theme.export() -> text, Theme.import(text)                     themes as plain text lines "key = value"

Keys: fontSize (pt), lineWidth, cornerRadius, spacing, iconSize (small|medium|large), invert (true|false), accent (black|gray).
Everything is kept in the setting kos_themes = { default = {...}, apps = { name = {...} }, saved = { name = {...} } }.
]]

local T = {}

---------------------------------------------------------------- the colours

local function gettext(s) return package.loaded["gettext"] and package.loaded["gettext"](s) or s end

T.COLORS = { { "background", "Background" }, { "primary", "Primary" }, { "secondary", "Secondary" }, { "tertiary", "Tertiary" } }
T.THEMES = {
    { id = "night", name = "Night blue", colors = { background = "#0e1e42", primary = "#60cdff", secondary = "#ff9d5c", tertiary = "#005fb8" } },
    { id = "day", name = "Pale blue", colors = { background = "#96bee8", primary = "#005fb8", secondary = "#d9711c", tertiary = "#9ecaf5" } },
}
T.revision = 0 -- counts the changes, for those who keep something made of the colours

--- Pure: "#rrggbb" or "rrggbb" or "#rgb" as { r, g, b }, or nil.
function T.rgb(hex)
    hex = tostring(hex):match("^%s*#?(%x+)%s*$") or ""
    if #hex == 3 then hex = hex:gsub("%x", "%0%0") end
    if #hex ~= 6 then return nil end
    return { tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16) }
end

--- Pure: { r, g, b } as "#rrggbb".
function T.hex(rgb)
    local out = "#"
    for i = 1, 3 do out = out .. ("%02x"):format(math.max(0, math.min(255, math.floor(rgb[i] + 0.5)))) end
    return out
end

local BLACK, WHITE = { 0, 0, 0 }, { 255, 255, 255 }
local function kit() return require("apps/kos/material") end

--- Pure: does this background want white text?
function T.isDark(rgb) return kit().contrastRatio(rgb, WHITE) >= kit().contrastRatio(rgb, BLACK) end

--- Pure: `rgb`, moved towards `to` in twentieths until it stands out `least` times from `from` (contrast as in WCAG).
function T.apart(rgb, from, to, least)
    for step = 0, 20 do
        local c = kit().mix(rgb, to, step / 20)
        if kit().contrastRatio(c, from) >= least then return c end
    end
    return to
end

--- Pure: the colours that are painted for a list of colours. The background is the chosen colour, everywhere.
-- A colour nobody could see on the background goes a little towards the ink; what lies under ink goes towards the background.
function T.solve(colors)
    local bg = T.rgb(colors.background)
    local dark = T.isDark(bg)
    local ink = dark and WHITE or BLACK
    local top, middle = bg, bg -- flat: the same colour at every x and y (masih, 2026-12-29)
    return {
        dark = dark, ink = ink, background = bg, top = top, middle = middle,
        primary = T.apart(T.rgb(colors.primary), middle, ink, 3),
        secondary = T.apart(T.rgb(colors.secondary), middle, ink, 2), -- lines and the fire, never text
        tertiary = T.apart(T.rgb(colors.tertiary), ink, middle, 3),
    }
end

--- Pure: what a program has to paint so that `rgb` is seen, with the gradient under everything (kernel/qcore/src/sky.rs).
function T.paint(rgb, middle, dark)
    local out = {}
    for i = 1, 3 do
        local s = middle[i]
        local v = dark and (rgb[i] - s) / math.max(1, 255 - s) or not dark and rgb[i] / math.max(1, s)
        out[i] = math.max(0, math.min(255, math.floor(v * 255 + 0.5)))
    end
    return out
end

--- Pure: the other way round: what is seen where a program paints `rgb`.
function T.seen(rgb, middle, dark)
    local out = {}
    for i = 1, 3 do
        local s = middle[i]
        out[i] = math.floor((dark and s + rgb[i] * (255 - s) / 255 or not dark and rgb[i] * s / 255) + 0.5)
    end
    return out
end

local function colorStore()
    local s = G_reader_settings and G_reader_settings.readSetting and G_reader_settings:readSetting("kos_colors") or {}
    s.own, s.changed = s.own or {}, s.changed or {}
    return s
end

local function keep(s)
    G_reader_settings:saveSetting("kos_colors", s)
    T.revision = T.revision + 1
end

function T.list()
    local s, out = colorStore(), {}
    for own, themes in ipairs{ T.THEMES, s.own } do
        for _, t in ipairs(themes) do
            local colors, changed = {}, s.changed[t.id]
            for _, c in ipairs(T.COLORS) do
                colors[c[1]] = changed and T.rgb(changed[c[1]]) and changed[c[1]] or t.colors[c[1]] or T.THEMES[1].colors[c[1]]
            end
            out[#out + 1] = { id = t.id, name = own == 2 and t.name or gettext(t.name), colors = colors, own = own == 2, changed = changed ~= nil and next(changed) ~= nil }
        end
    end
    return out
end

local function find(id)
    for _, t in ipairs(T.list()) do if t.id == id then return t end end
end

local function isNight() local ok, D = pcall(require, "device") return ok and D.screen ~= nil and D.screen.night_mode == true end

--- The theme for the night look or the day look: the chosen one, else the first in the list that fits.
function T.current(dark)
    if dark == nil then dark = isNight() end
    local list, want = T.list(), colorStore()[dark and "dark" or "light"]
    local first
    for _, t in ipairs(list) do
        if T.isDark(T.rgb(t.colors.background)) == dark then
            if t.id == want then return t end
            first = first or t
        end
    end
    if first then return first end
    for _, t in ipairs(T.THEMES) do -- all were changed to the other side: the built-in colours
        if T.isDark(T.rgb(t.colors.background)) == dark then return { id = t.id, name = gettext(t.name), colors = t.colors } end
    end
end

local shown = {}
function T.shown(dark)
    local key = dark and "dark" or "light"
    local hit = shown[key]
    if not hit or hit.revision ~= T.revision or hit.settings ~= G_reader_settings then
        hit = { revision = T.revision, settings = G_reader_settings, colors = T.solve(T.current(dark).colors) }
        shown[key] = hit
    end
    return hit.colors
end

function T.choose(id)
    local t = find(id)
    if not t then return false end
    local s, dark = colorStore(), T.isDark(T.rgb(t.colors.background))
    s[dark and "dark" or "light"] = id
    keep(s)
    if dark ~= isNight() then
        require("ui/uimanager"):broadcastEvent(require("ui/event"):new("ToggleNightMode")) -- publishes too
    else
        T.publish()
        G_reader_settings:flush()
    end
    return true
end

--- Changes one colour of a theme. When it is the one in use, it stays in use.
function T.setColor(id, key, hex)
    local rgb, t = T.rgb(hex), find(id)
    if not rgb or not t then return false end
    local used, s = T.current().id == id, colorStore()
    s.changed[id] = s.changed[id] or {}
    s.changed[id][key] = T.hex(rgb)
    keep(s)
    if used then T.choose(id) end
    return true
end

--- Back to the colours the theme came with (an own one: those it was made with).
function T.reset(id)
    local used, s = T.current().id == id, colorStore()
    s.changed[id] = nil
    keep(s)
    if used then T.choose(id) end
end

--- A new theme with the colours of the one in use. Returns its id.
function T.add(name)
    local s, colors, n = colorStore(), {}, 1
    for k, v in pairs(T.current().colors) do colors[k] = v end
    while find("own" .. n) do n = n + 1 end
    s.own[#s.own + 1] = { id = "own" .. n, name = name, colors = colors }
    keep(s)
    T.choose("own" .. n)
    return "own" .. n
end

function T.remove(id)
    local used, s = T.current().id == id, colorStore()
    for i, t in ipairs(s.own) do
        if t.id == id then
            table.remove(s.own, i)
            s.changed[id] = nil
            keep(s)
            if used then T.choose(T.current().id) end
            return true
        end
    end
    return false
end

--- Pure: the colour of what was not computed (Style.unmade): the background with a quarter of the second colour.
function T.unmade(c)
    local out = {}
    for i = 1, 3 do out[i] = math.floor(c.background[i] * 0.75 + c.secondary[i] * 0.25 + 0.5) end
    return out
end

--- The colours as others read them: what is really seen, for the night look and the day look.
function T.json()
    local Style = require("apps/kos/winstyle")
    local parts = {}
    for _, look in ipairs{ "light", "dark" } do
        local dark = look == "dark"
        local c, lines, names, flat = T.shown(dark), {}, {}, {}
        for name, rgb in pairs(Style.greys(dark)) do flat[name] = T.seen(rgb, c.middle, dark) end
        flat.accent, flat.opposite, flat.on, flat.sky1, flat.sky2, flat.unmade = c.primary, c.secondary, c.tertiary, c.top, c.background, T.unmade(c)
        for name in pairs(flat) do names[#names + 1] = name end
        table.sort(names)
        for i, name in ipairs(names) do lines[i] = ('    "%s": "%s"'):format(name, T.hex(flat[name])) end
        parts[#parts + 1] = ('  "%s": {\n%s\n  }'):format(look, table.concat(lines, ",\n"))
    end
    local Quantum = require("apps/kos/ui/quantum")
    local place = G_reader_settings:readSetting("kos_time_place") -- the control for time (ui/timebar.lua)
    return ('{\n  "look": "%s",\n  "quantum": { "step": %d, "padding": %d },\n  "motion": %s,\n  "blur": %s,%s\n%s\n}\n'):format(isNight() and "dark" or "light",
        Quantum.px(), Quantum.padding(), tostring(G_reader_settings:isTrue("kos_motion")), tostring(G_reader_settings:nilOrTrue("kos_blur")),
        place and ('\n  "time": [%.3f, %.3f],'):format(place[1], place[2]) or "", table.concat(parts, ",\n"))
end

function T.publish()
    local ok, dir = pcall(function() return require("datastorage"):getSettingsDir() end)
    if not ok then return end
    local path, text = dir .. "/theme.json", T.json()
    local f = io.open(path, "rb")
    local old = f and f:read("*a")
    if f then f:close() end
    if old == text then return end
    f = io.open(path .. ".new", "wb")
    if not f then return end
    f:write(text)
    f:close()
    os.rename(path .. ".new", path) -- whole or not at all: another program may be reading
end

---------------------------------------------------------------- sizes and lines, for apps made with Theme.forApp

local BASE = {
    fontSize = 17, lineWidth = 2, cornerRadius = 10, spacing = 8,
    iconSize = "medium", invert = false, accent = "gray",
    style = "material", contrastMode = "balanced", elevation = 2,
    gradient = true, grayTint = "cool",
}
local KEYS = {
    fontSize = "number", lineWidth = "number", cornerRadius = "number", spacing = "number",
    iconSize = "string", invert = "boolean", accent = "string",
    style = "string", contrastMode = "string", elevation = "number",
    gradient = "boolean", grayTint = "string",
}

local function store()
    local s = G_reader_settings:readSetting("kos_themes")
    if type(s) ~= "table" then s = {}; G_reader_settings:saveSetting("kos_themes", s) end
    s.default = s.default or {}; s.apps = s.apps or {}; s.saved = s.saved or {}
    return s
end

local function merge(...)
    local out = {}
    for _, t in ipairs({ ... }) do for k, v in pairs(t) do out[k] = v end end
    return out
end

function T.default() return merge(BASE, store().default) end

function T.forApp(name)
    local t = merge(BASE, store().default, store().apps[name] or {})
    local ok, Font = pcall(require, "ui/font")
    if ok and Font and Font.getFace then t.face = Font:getFace("cfont", t.fontSize) end
    return t
end

local function check(key, value)
    local want = KEYS[key]
    if not want then return false, "unknown key " .. tostring(key) end
    if type(value) ~= want then return false, key .. " must be a " .. want end
    if want == "number" and (value < 0 or value > 200) then return false, key .. " out of range" end
    if key == "iconSize" and not ({ small = 1, medium = 1, large = 1 })[value] then return false, "iconSize is small, medium or large" end
    if key == "accent" and not ({ black = 1, gray = 1 })[value] then return false, "accent is black or gray" end
    if key == "style" and not ({ material = 1, classic = 1 })[value] then return false, "style is material or classic" end
    if key == "contrastMode" and not ({ soft = 1, balanced = 1, crisp = 1 })[value] then return false, "contrastMode is soft, balanced or crisp" end
    if key == "grayTint" and not ({ cool = 1, neutral = 1 })[value] then return false, "grayTint is cool or neutral" end
    if key == "elevation" and (value < 0 or value > 5) then return false, "elevation is 0..5" end
    return true
end

function T.set(name, key, value)
    local ok, err = check(key, value); if not ok then return false, err end
    local s = store()
    if name == "default" then s.default[key] = value
    else s.apps[name] = s.apps[name] or {}; s.apps[name][key] = value end
    G_reader_settings:saveSetting("kos_themes", s)
    return true
end

function T.clear(name, key)
    local s = store()
    local t = (name == "default") and s.default or s.apps[name]
    if t then t[key] = nil end
    G_reader_settings:saveSetting("kos_themes", s)
end

function T.saveAs(name) local s = store(); s.saved[name] = merge(s.default); G_reader_settings:saveSetting("kos_themes", s) end
function T.use(name)
    local s = store()
    if not s.saved[name] then return false, "no theme called " .. name end
    s.default = merge(s.saved[name]); G_reader_settings:saveSetting("kos_themes", s); return true
end
function T.names() local t = {}; for k in pairs(store().saved) do t[#t + 1] = k end table.sort(t); return t end

function T.export()
    local lines, keys = {}, {}
    for k in pairs(KEYS) do keys[#keys + 1] = k end
    table.sort(keys)
    local d = T.default()
    for _, k in ipairs(keys) do lines[#lines + 1] = k .. " = " .. tostring(d[k]) end
    return table.concat(lines, "\n")
end

function T.import(text)
    local n = 0
    for k, v in text:gmatch("(%w+)%s*=%s*([^\n]+)") do
        local want = KEYS[k]
        local val = v
        if want == "number" then val = tonumber(v) elseif want == "boolean" then val = (v == "true") end
        if want and T.set("default", k, val) then n = n + 1 end
    end
    return n
end

return T
