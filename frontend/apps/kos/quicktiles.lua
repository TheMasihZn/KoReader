-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Quick settings tiles, the way Android's notification shade has them: a grid of tiles, each with an icon,
a label and a state line, filled when on and outlined when off. Tap toggles, long-press opens the
feature's full settings, edit mode reorders and hides tiles.

This module is pure (no screen, no KOReader requires): everything that touches the device goes through
a `ctx` adapter, so tools/corridor/test.lua checks it on the desktop.

ctx (all optional):
  isTrue(k) nilOrTrue(k) read(k) save(k, v) del(k)      settings (G_reader_settings)
  broadcast(event_name)                                 UIManager:broadcastEvent
  has(need) -> bool                                     "frontlight", "gsensor", "plugin:q", ...
  wifiOn() -> bool  frontlight() -> percent|nil  boundsOn() toggleBounds()
  pluginEnabled(name) pluginLoaded(name) setPluginEnabled(name, on)
  applyScaling()                                        after interface / text size changed
  publishTheme()                                        after a setting that Android's screens and web pages follow
  apply(name, value) -> value                           slider tiles: e.g. "speech" sets the reply speed

Tile descriptor:
  id, title, icon (svg name), kind, help, needs, hidden (not shown until added in edit mode),
  settings = { menu = "text of the main-menu item" } | { app = id } | { event = name } (long-press)
  kind "bool":   key, default (bool), event (broadcast after toggling), on_label/off_label
  kind "cycle":  key, default, values = { {value, label}, ... }, off_value, reset_nil, after = "scaling"
  kind "wifi" | "night" | "rotation" | "bounds"           device toggles
  kind "action": event | app, value = "frontlight"        tap opens something, state line shows a value
  kind "plugin": plugin (name)                            on/off in plugins_disabled
  kind "slider": key, min, max, step, default, unit, apply   a value along the tile: tap where you want it
                 (left edge = min, right edge = max); ctx.apply(apply, v) makes it live
]]

local QuickTiles = {}

QuickTiles.SETTINGS_KEY = "kos_quicktiles"

-- Android's quick settings sizes, in dp.
QuickTiles.DP = {
    tile_h = 72,     -- large tile
    min_tile_w = 156, -- a column needs at least this
    gap = 8,
    pad = 12,
    radius = 20,
    icon = 28,
    bar_h = 48,      -- bottom bar: edit, page, settings
}

local function back_values()
    return {
        { "prompt", "Asks" },
        { "always", "Exits" },
        { "leave", "Leaves app" },
        { "disable", "Off" },
    }
end

local function size_values()
    return { { 85, "85%" }, { 100, "100%" }, { 115, "115%" }, { 130, "130%" }, { 150, "150%" } }
end

--- Built-in tiles, in their default order (the most used first).
QuickTiles.TILES = {
    { id = "wifi", title = "Wi-Fi", icon = "kos.qs.wifi", kind = "wifi",
      settings = { menu = "Wi-Fi connection" },
      help = "Turns wireless networking on or off. On Android this opens Android's own Wi-Fi switch." },
    { id = "night", title = "Night mode", icon = "kos.qs.night", kind = "night",
      settings = { menu = "Night mode" },
      help = "Inverts the screen: light text on black." },
    { id = "frontlight", title = "Light", icon = "kos.qs.light", kind = "action", event = "ShowFlDialog",
      value = "frontlight", needs = "frontlight", settings = { event = "ShowFlDialog" },
      help = "Brightness and warmth." },
    { id = "voice_speed", title = "Voice speed", icon = "kos.qs.voice", kind = "slider", key = "voice_tts_rate",
      min = 0.5, max = 3, step = 0.05, default = 1, unit = "×", apply = "speech",
      help = "How fast spoken replies are read out (0.5× to 3×). Tap along the tile: left is slower, right is faster. It applies at once, to every reply." },
    { id = "hold_time", title = "Long press", icon = "kos.qs.pen", kind = "slider", key = "ges_hold_interval_ms",
      min = 200, max = 1500, step = 50, default = 500, unit = " ms", apply = "hold",
      help = "How long a finger rests until it counts as a long press, everywhere in UniOS. A long press first shows the name of a thing." },
    { id = "rotation", title = "Rotation lock", icon = "kos.qs.rotation", kind = "rotation",
      settings = { menu = "Rotation" },
      help = "Keeps the current rotation: nothing turns the screen behind your back. With a rotation sensor this is Android's auto-rotate." },
    { id = "text_size", title = "Text size", icon = "kos.qs.textsize", kind = "cycle", key = "kos_text_scale",
      default = 100, reset_nil = 100, off_value = 100, values = size_values(), after = "scaling",
      settings = { menu = "Text size (sp)" },
      help = "Like Android's font size: menu and dialog text only. Book text has its own size." },
    { id = "spen_mode", title = "S Pen mode", icon = "kos.qs.pen", kind = "bool", key = "kos_spen_mode",
      help = "While it is on, the pen leaves a trail on the screen until you lift it. On Android a finger leaves none." },
    { id = "q_sync", title = "Q sync", icon = "kos.qs.sync", kind = "bool", key = "q_publish", default = true,
      event = "KosQPublishChanged", needs = "plugin:q", settings = { menu = "Publish every 15 minutes" },
      on_label = "Every 15 min", off_label = "Paused",
      help = "Q publishes what this device holds to <storage>/Q every 15 minutes while UniOS is on screen." },
    { id = "back", title = "Back button", icon = "kos.qs.back", kind = "cycle", key = "back_to_exit",
      default = "prompt", off_value = "disable", values = back_values(),
      settings = { menu = "Back to exit" },
      help = "What Back does when there is nothing left to go back to: ask, exit, leave UniOS running, or nothing." },
    { id = "dock_keyboard", title = "Key dock", icon = "kos.qs.dock", kind = "bool", key = "dock_keyboard",
      default = true,
      help = "The keyboard gets its own strip at the bottom: it never covers what you type into." },
    { id = "ui_size", title = "Interface size", icon = "kos.qs.uisize", kind = "cycle", key = "kos_ui_scale",
      default = 100, reset_nil = 100, off_value = 100, values = size_values(), after = "scaling",
      settings = { menu = "Interface size (dp)" },
      help = "Like Android's display size: buttons, icons, spacing and text together." },
    { id = "kbd_layout", title = "Keyboard", icon = "kos.qs.keyboard", kind = "cycle", key = "keyboard_layout_default",
      default = "en", off_value = "en", values = { { "en", "QWERTY" }, { "qk", "Q optimized" } },
      settings = { menu = "Keyboard layout" },
      help = "Default keyboard: standard QWERTY or the Q finger-travel optimized layout." },
    { id = "popup_scale", title = "Pop-up scale", icon = "kos.qs.popup", kind = "bool", key = "kos_popup_autoscale",
      default = true, after = "scaling",
      help = "In a small Android pop-up window, scale everything down like a desktop app window." },
    { id = "latex_live", title = "Live LaTeX", icon = "kos.qs.latex", kind = "bool", key = "kos_latex_live_preview",
      default = true,
      help = "Shows typed LaTeX rendered in its own strip while you type." },
    { id = "navbar", title = "Nav bar", icon = "kos.qs.navbar", kind = "bool", key = "kos_navbar", default = true,
      help = "Back and Home bar at the bottom of app windows." },
    { id = "win11_bar", title = "Window buttons", icon = "kos.qs.window", kind = "bool", key = "kos_win11_titlebar",
      default = true,
      help = "Minimize, maximize and close buttons on app windows." },
    { id = "home_view", title = "Home style", icon = "kos.qs.home", kind = "cycle", key = "kos_home_view",
      default = "chat", off_value = "chat", values = { { "chat", "Chat" }, { "grid", "Grid" } },
      help = "Home screen as an icon grid or as plain chat lines." },
    { id = "key_toolbar", title = "Key bar", icon = "kos.qs.toolbar", kind = "bool", key = "kos_keyboard_toolbar",
      default = true,
      help = "Paste, audio and next-key row above the keyboard." },
    { id = "flat_ui", title = "Flat look", icon = "kos.qs.flat", kind = "bool", key = "kos_flat_design", default = true,
      help = "Soft outlines and tonal depth (turn off on e-ink)." },
    { id = "keyjump", title = "Key jump", icon = "kos.qs.keyjump", kind = "bool", key = "kos_keyjump", default = true,
      help = "On a hardware keyboard, a letter presses the matching visible button." },
    { id = "motion", title = "Motion", icon = "kos.qs.motion", kind = "bool", key = "kos_motion", default = false, after = "theme",
      help = "Windows grow out of what you touched, lists give way at their end, and what you set glows once. Off, as in the beginning: everything changes at once, and the fire at the start is the only animation. E-ink never moves." },
    { id = "blur", title = "Blur", icon = "kos.qs.blur", kind = "bool", key = "kos_blur", default = true, after = "theme",
      help = "Off: no blur is computed anywhere, not behind a keyboard, not in an icon that changes, not in a web page. One plain colour stands in its place." },
    { id = "live_menus", title = "Update live", icon = "kos.qs.sync", kind = "bool", key = "kos_live_menus", default = true,
      help = "Off: a page that changes by itself keeps its last picture. The part that is out of date has the same plain colour as a blur that is switched off, until you touch the screen." },
    { id = "hand_font", title = "Handwriting", icon = "kos.qs.latex", kind = "bool", key = "kos_hand_font", default = true,
      help = "All of UniOS in its own handwriting. Off: the plain letters from before (after a restart)." },
    { id = "latex_all", title = "LaTeX text", icon = "kos.qs.latex", kind = "bool", key = "latex_everywhere",
      default = true, hidden = true,
      help = "LaTeX commands become symbols in menus, dialogs and viewers (after a restart)." },
    { id = "bounds", title = "Layout bounds", icon = "kos.qs.bounds", kind = "bounds", hidden = true,
      help = "Draws the bounds of every UI box, like Android's developer option." },
    { id = "plugins", title = "Plugins", icon = "kos.qs.plugin", kind = "action", menu_open = "Plugin management",
      settings = { menu = "Plugin management" }, hidden = true,
      help = "All plugins, built-in and your own. Each plugin can also be its own tile: add it in edit mode." },
}

local function has(ctx, need)
    if not need then return true end
    if not ctx.has then return true end
    return ctx.has(need) and true or false
end

--- One tile per plugin, from PluginLoader's lists: { {name, fullname, icon}, ... }.
-- Plugin tiles start hidden: Android puts extra tiles in the edit pool.
function QuickTiles.pluginTiles(plugins, skip)
    local out = {}
    for _, p in ipairs(plugins or {}) do
        if p.name and p.name ~= (skip or "quicktoggles") then
            out[#out + 1] = {
                id = "plugin:" .. p.name,
                title = p.fullname or p.name,
                icon = p.icon or "kos.qs.plugin",
                kind = "plugin",
                plugin = p.name,
                hidden = true,
                settings = p.has_app and { app = p.name } or { menu = "Plugin management" },
                help = p.description or "",
            }
        end
    end
    table.sort(out, function(a, b) return a.title:lower() < b.title:lower() end)
    return out
end

--- Every tile available on this device: built-ins whose needs are met, then plugin tiles.
function QuickTiles.catalog(ctx, plugins)
    ctx = ctx or {}
    local out = {}
    for _, t in ipairs(QuickTiles.TILES) do
        if has(ctx, t.needs) then out[#out + 1] = t end
    end
    -- every service is a switch (apps/kos/services.lua)
    local ok_s, Services = pcall(require, "apps/kos/services")
    if ok_s then
        for _, t in ipairs(Services.tiles()) do
            if has(ctx, t.needs) then out[#out + 1] = t end
        end
    end
    for _, t in ipairs(QuickTiles.pluginTiles(plugins)) do out[#out + 1] = t end
    return out
end

function QuickTiles.byId(catalog, id)
    for _, t in ipairs(catalog or QuickTiles.TILES) do
        if t.id == id then return t end
    end
end

-- State --------------------------------------------------------------------------------------------

local function boolValue(tile, ctx)
    if tile.default then
        if ctx.nilOrTrue then return ctx.nilOrTrue(tile.key) and true or false end
        local v = ctx.read and ctx.read(tile.key)
        return v ~= false
    end
    if ctx.isTrue then return ctx.isTrue(tile.key) and true or false end
    return (ctx.read and ctx.read(tile.key)) == true
end

local function cycleValue(tile, ctx)
    local v = ctx.read and ctx.read(tile.key)
    if v == nil then v = tile.default end
    return v
end

local function labelOf(tile, v)
    for _, pair in ipairs(tile.values) do
        if pair[1] == v then return pair[2] end
    end
    return tostring(v)
end

--- `{ active, value, tone }` for a tile: active = filled look, value = the state line,
-- tone = "on" | "off" | "action".
function QuickTiles.state(tile, ctx)
    ctx = ctx or {}
    local kind = tile.kind
    local function onoff(on, on_l, off_l)
        on = on and true or false
        return { active = on, value = on and (on_l or "On") or (off_l or "Off"), tone = on and "on" or "off" }
    end
    if kind == "bool" then
        return onoff(boolValue(tile, ctx), tile.on_label, tile.off_label)
    elseif kind == "cycle" then
        local v = cycleValue(tile, ctx)
        local on = v ~= tile.off_value
        return { active = on, value = labelOf(tile, v), tone = on and "on" or "off" }
    elseif kind == "wifi" then
        return onoff(ctx.wifiOn and ctx.wifiOn())
    elseif kind == "night" then
        return onoff(ctx.isTrue and ctx.isTrue("night_mode"))
    elseif kind == "rotation" then
        if has(ctx, "gsensor") and ctx.has then
            -- with a sensor the tile is Android's auto-rotate: filled while rotation follows the sensor
            local ignore = ctx.isTrue and ctx.isTrue("input_ignore_gsensor")
            return onoff(not ignore, "Auto-rotate", "Locked")
        end
        return onoff(ctx.isTrue and ctx.isTrue("lock_rotation"), "Locked", "Follows view")
    elseif kind == "bounds" then
        return onoff(ctx.boundsOn and ctx.boundsOn())
    elseif kind == "slider" then
        local v = QuickTiles.snap(tile, ctx.read and ctx.read(tile.key))
        return { active = true, value = QuickTiles.sliderLabel(tile, v), tone = "on",
            fraction = (v - tile.min) / (tile.max - tile.min) }
    elseif kind == "plugin" then
        local enabled = ctx.pluginEnabled and ctx.pluginEnabled(tile.plugin)
        local loaded = ctx.pluginLoaded and ctx.pluginLoaded(tile.plugin)
        local value
        if enabled and loaded == false then value = "On after restart"
        elseif not enabled and loaded then value = "Off after restart"
        else value = enabled and "On" or "Off" end
        return { active = enabled and true or false, value = value, tone = enabled and "on" or "off" }
    end
    -- action
    local value = "Open"
    if tile.value == "frontlight" and ctx.frontlight then
        local pct = ctx.frontlight()
        if pct then value = ("%d%%"):format(pct) end
    end
    return { active = false, value = value, tone = "action" }
end

--- A slider's value, clamped to its range and snapped to its step.
function QuickTiles.snap(tile, v)
    v = tonumber(v) or tile.default or tile.min
    if v < tile.min then v = tile.min elseif v > tile.max then v = tile.max end
    local step = tile.step or 0.01
    v = tile.min + math.floor((v - tile.min) / step + 0.5) * step
    return math.min(tile.max, v)
end

function QuickTiles.sliderLabel(tile, v)
    local s = string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")
    return s .. (tile.unit or "")
end

--- Tap at `fraction` (0 = left edge, 1 = right edge) of a slider tile: sets and applies the value.
function QuickTiles.slide(tile, ctx, fraction)
    ctx = ctx or {}
    fraction = math.max(0, math.min(1, tonumber(fraction) or 0))
    local v = QuickTiles.snap(tile, tile.min + fraction * (tile.max - tile.min))
    if tile.apply and ctx.apply then v = QuickTiles.snap(tile, ctx.apply(tile.apply, v) or v) end
    if ctx.save then ctx.save(tile.key, v) end
    return QuickTiles.state(tile, ctx), "changed"
end

--- The value after `v` in a cycle tile.
function QuickTiles.nextValue(tile, v)
    for i, pair in ipairs(tile.values) do
        if pair[1] == v then return tile.values[i % #tile.values + 1][1] end
    end
    return tile.values[1][1]
end

--- Tap: changes the setting (or sends the event) and returns the new state. Every change goes through ctx,
-- so the real settings are what change. Returns state, effect ("changed" | "opened" | "restart").
function QuickTiles.toggle(tile, ctx)
    ctx = ctx or {}
    local kind = tile.kind
    local effect = "changed"
    if kind == "bool" then
        local on = boolValue(tile, ctx)
        if ctx.save then ctx.save(tile.key, not on) end
        if tile.event and ctx.broadcast then ctx.broadcast(tile.event) end
    elseif kind == "cycle" then
        local nxt = QuickTiles.nextValue(tile, cycleValue(tile, ctx))
        if tile.reset_nil ~= nil and nxt == tile.reset_nil and ctx.del then
            ctx.del(tile.key)
        elseif ctx.save then
            ctx.save(tile.key, nxt)
        end
    elseif kind == "wifi" then
        if ctx.broadcast then ctx.broadcast("ToggleWifi") end
    elseif kind == "night" then
        if ctx.broadcast then ctx.broadcast("ToggleNightMode") end
    elseif kind == "rotation" then
        if has(ctx, "gsensor") and ctx.has then
            if ctx.broadcast then ctx.broadcast("ToggleGSensor") end
        elseif ctx.save then
            ctx.save("lock_rotation", not (ctx.isTrue and ctx.isTrue("lock_rotation")))
        end
    elseif kind == "bounds" then
        if ctx.toggleBounds then ctx.toggleBounds() end
    elseif kind == "slider" then
        -- tapped without a position (keys, voice): one big step up, back to the start after the end
        local v = QuickTiles.snap(tile, ctx.read and ctx.read(tile.key))
        local nxt = v + 0.25 * (tile.max - tile.min) / 2.5
        if v >= tile.max - 1e-9 then nxt = tile.min end
        return QuickTiles.slide(tile, ctx, (math.min(nxt, tile.max) - tile.min) / (tile.max - tile.min))
    elseif kind == "plugin" then
        local enabled = ctx.pluginEnabled and ctx.pluginEnabled(tile.plugin)
        if ctx.setPluginEnabled then ctx.setPluginEnabled(tile.plugin, not enabled) end
        local st = QuickTiles.state(tile, ctx)
        return st, st.value:find("restart", 1, true) and "restart" or "changed"
    else
        effect = "opened"
        if tile.event and ctx.broadcast then
            ctx.broadcast(tile.event)
        elseif tile.app and ctx.openApp then
            ctx.openApp(tile.app)
        elseif tile.menu_open and ctx.openMenu then
            ctx.openMenu(tile.menu_open)
        end
    end
    if tile.after == "scaling" and ctx.applyScaling then ctx.applyScaling() end
    if tile.after == "theme" and ctx.publishTheme then ctx.publishTheme() end -- Android's screens and web pages follow
    return QuickTiles.state(tile, ctx), effect
end

--- Long-press: where the feature's full settings are. Returns { menu = text } | { app = id } |
-- { event = name } | { info = text }.
function QuickTiles.settingsTarget(tile)
    if tile.settings then return tile.settings end
    return { info = tile.help or tile.title }
end

-- Layout: which tiles show, in what order ------------------------------------------------------------

--- saved = { order = {ids shown, in order}, hidden = {id = true} } (G_reader_settings kos_quicktiles).
-- A tile shows if it is in `order`, or if it is new (in neither list) and not hidden by default.
-- Returns { shown = {tile...}, pool = {tile...} } (pool = the tiles edit mode offers to add).
function QuickTiles.layout(catalog, saved)
    saved = saved or {}
    local order, hidden = saved.order or {}, saved.hidden or {}
    local by_id, placed = {}, {}
    for _, t in ipairs(catalog) do by_id[t.id] = t end
    local shown, pool = {}, {}
    for _, id in ipairs(order) do
        local t = by_id[id]
        if t and not hidden[id] and not placed[id] then
            shown[#shown + 1] = t
            placed[id] = true
        end
    end
    for _, t in ipairs(catalog) do
        if not placed[t.id] then
            if hidden[t.id] or t.hidden then
                pool[#pool + 1] = t
            else
                shown[#shown + 1] = t
            end
            placed[t.id] = true
        end
    end
    return { shown = shown, pool = pool }
end

local function ids(list)
    local out = {}
    for i, t in ipairs(list) do out[i] = t.id end
    return out
end

--- What to save after an edit: the shown order, and every tile the user hid.
function QuickTiles.serialize(lay, prev)
    local hidden = {}
    for _, t in ipairs(lay.pool) do
        if not t.hidden then hidden[t.id] = true end -- hidden by default needs no entry
    end
    -- tiles hidden earlier that are not available right now (a plugin removed) stay hidden
    local known = {}
    for _, t in ipairs(lay.shown) do known[t.id] = true end
    for _, t in ipairs(lay.pool) do known[t.id] = true end
    for id in pairs(prev and prev.hidden or {}) do
        if not known[id] then hidden[id] = true end
    end
    return { order = ids(lay.shown), hidden = hidden }
end

local function indexOf(list, id)
    for i, t in ipairs(list) do if t.id == id then return i end end
end

--- Moves tile `id` to position `to` among the shown tiles (clamped).
function QuickTiles.move(lay, id, to)
    local i = indexOf(lay.shown, id)
    if not i then return false end
    local t = table.remove(lay.shown, i)
    to = math.max(1, math.min(#lay.shown + 1, to))
    table.insert(lay.shown, to, t)
    return true
end

--- Hides a shown tile (it goes to the pool, first, like Android puts a removed tile at the top of the pool).
function QuickTiles.hide(lay, id)
    local i = indexOf(lay.shown, id)
    if not i then return false end
    table.insert(lay.pool, 1, table.remove(lay.shown, i))
    return true
end

--- Shows a pool tile at `at` (default: the end).
function QuickTiles.add(lay, id, at)
    local i = indexOf(lay.pool, id)
    if not i then return false end
    local t = table.remove(lay.pool, i)
    at = math.max(1, math.min(#lay.shown + 1, at or (#lay.shown + 1)))
    table.insert(lay.shown, at, t)
    return true
end

-- Grid ------------------------------------------------------------------------------------------------

--- Columns for a width in dp: 2 on a phone (and the Fold's cover screen), 3 on a small tablet, 4 unfolded.
function QuickTiles.columns(width_dp, min_tile_dp)
    min_tile_dp = min_tile_dp or QuickTiles.DP.min_tile_w
    local cols = math.floor((width_dp or 0) / min_tile_dp)
    return math.max(2, math.min(4, cols))
end

--- `cell`: a quantum in pixels: then the tiles stand on the lines of the grid of the whole page (ui/grid.lua), without gaps of their own.
-- Pixel grid for a panel of width x height px with `px_per_dp`, and `n` tiles.
-- The bottom bar takes its own strip: tiles never sit under it. `bar_px`: its measured height, if known.
-- Returns { cols, rows, per_page, pages, tile_w, tile_h, gap, pad, bar_h, grid_h }.
function QuickTiles.grid(width, height, px_per_dp, n, bar_px, cell)
    local D = QuickTiles.DP
    local dp = function(v) return math.floor(v * px_per_dp + 0.5) end
    local pad, gap, bar_h = dp(D.pad), dp(D.gap), bar_px or dp(D.bar_h)
    local inner_w = math.max(1, width - 2 * pad)
    local cols = QuickTiles.columns(inner_w / px_per_dp)
    local tile_w = math.max(1, math.floor((inner_w - (cols - 1) * gap) / cols))
    local tile_h = dp(D.tile_h)
    if cell then
        pad, gap = 0, 0
        cols = QuickTiles.columns(width / px_per_dp)
        tile_w = math.max(1, math.floor(width / cols / cell)) * cell
        tile_h = 2 * cell
    end
    local grid_h = math.max(0, height - 2 * pad - gap - bar_h)
    local rows = math.max(1, math.floor((grid_h + gap) / (tile_h + gap)))
    local per_page = rows * cols
    local pages = math.max(1, math.ceil((n or 0) / per_page))
    return {
        cols = cols, rows = rows, per_page = per_page, pages = pages,
        tile_w = tile_w, tile_h = tile_h, gap = gap, pad = pad, bar_h = bar_h, grid_h = grid_h,
    }
end

--- The tiles on page `p` (1-based, clamped).
function QuickTiles.page(list, g, p)
    p = math.max(1, math.min(g.pages, p or 1))
    local out = {}
    for i = (p - 1) * g.per_page + 1, math.min(#list, p * g.per_page) do out[#out + 1] = list[i] end
    return out, p
end

return QuickTiles
