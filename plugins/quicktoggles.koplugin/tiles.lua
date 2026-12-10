--[[--
Pure tile definitions and grid layout math for Quick Toggles (Android notification-shade style).
Tested without KOReader in tools/corridor/kos_ui_test.lua.
]]

local QuickTiles = {}

--- Adaptive column count for Android Quick Settings grid:
-- narrow pop-up -> 2 cols, phone / Fold cover -> 3 cols, unfolded / DeX -> 4 cols.
function QuickTiles.columns(width_px, min_tile_px)
    width_px = math.max(1, width_px or 600)
    min_tile_px = math.max(60, min_tile_px or 150)
    local cols = math.floor(width_px / min_tile_px)
    if cols < 2 then return 2 end
    if cols > 4 then return 4 end
    return cols
end

--- Built-in quick toggle tile descriptors.
-- Each descriptor has:
--   id, title, glyph (compact visual badge), kind ("bool_setting"|"choice_pair"|"wifi"|"night"|"bounds"|"action"),
--   key (G_reader_settings key), default (bool), on_label/off_label, help
QuickTiles.TILES = {
    {
        id = "wifi",
        title = "Wi-Fi",
        glyph = "⌁",
        kind = "wifi",
        help = "Toggle wireless networking on or off.",
    },
    {
        id = "night",
        title = "Night mode",
        glyph = "☾",
        kind = "night",
        help = "Invert screen colours for low-light reading and OLED power savings.",
    },
    {
        id = "dock_keyboard",
        title = "Key dock",
        glyph = "⬓",
        kind = "bool_setting",
        key = "dock_keyboard",
        default = true,
        help = "Give the virtual keyboard its own bottom strip instead of covering content.",
    },
    {
        id = "popup_scale",
        title = "Pop-up scale",
        glyph = "⤢",
        kind = "bool_setting",
        key = "kos_popup_autoscale",
        default = true,
        help = "Scale keyboard and UI proportionally like a desktop app in Android pop-up windows.",
    },
    {
        id = "latex_live",
        title = "Live LaTeX",
        glyph = "∑",
        kind = "bool_setting",
        key = "kos_latex_live_preview",
        default = true,
        help = "Show live rendered LaTeX symbols in a dedicated strip as you type in any input box.",
    },
    {
        id = "latex_all",
        title = "LaTeX text",
        glyph = "α",
        kind = "bool_setting",
        key = "latex_everywhere",
        default = true,
        help = "Render LaTeX commands to Unicode symbols in menus, dialogs and viewers (after restart).",
    },
    {
        id = "kbd_layout",
        title = "Keyboard",
        glyph = "⌨",
        kind = "choice_pair",
        key = "keyboard_layout_default",
        on_value = "qk",
        off_value = "en",
        on_label = "Q-Opt",
        off_label = "QWERTY",
        help = "Switch default keyboard between Q finger-travel optimized (QK) and standard QWERTY.",
    },
    {
        id = "win11_bar",
        title = "Win11 bar",
        glyph = "▭",
        kind = "bool_setting",
        key = "kos_win11_titlebar",
        default = true,
        help = "Show Windows 11 style minimize / maximize / close buttons on app windows.",
    },
    {
        id = "navbar",
        title = "Nav bar",
        glyph = "◁○",
        kind = "bool_setting",
        key = "kos_navbar",
        default = true,
        help = "Show the Android-style Back and Home bar at the bottom of app windows.",
    },
    {
        id = "home_view",
        title = "Home style",
        glyph = "⊞",
        kind = "choice_pair",
        key = "kos_home_view",
        on_value = "grid",
        off_value = "chat",
        on_label = "Grid",
        off_label = "Chat",
        help = "Switch the Home screen between an Android icon grid and plain chat lines.",
    },
    {
        id = "key_toolbar",
        title = "Key bar",
        glyph = "📋",
        kind = "bool_setting",
        key = "kos_keyboard_toolbar",
        default = true,
        help = "Show the Paste / Audio / Next-key row right above the keyboard.",
    },
    {
        id = "flat_ui",
        title = "Flat UI",
        glyph = "◫",
        kind = "bool_setting",
        key = "kos_flat_design",
        default = true,
        help = "Softer outlines and tonal depth for OLED screens (turn off on e-ink).",
    },
    {
        id = "keyjump",
        title = "Key jump",
        glyph = "⚡",
        kind = "bool_setting",
        key = "kos_keyjump",
        default = true,
        help = "Pressing a letter on a hardware keyboard activates the matching visible button.",
    },
    {
        id = "bounds",
        title = "Bounds",
        glyph = "⛶",
        kind = "bounds",
        help = "Draw Android-style layout bounds around UI containers for debugging.",
    },
    {
        id = "frontlight",
        title = "Light",
        glyph = "☀",
        kind = "action",
        event = "ShowFlDialog",
        subtitle = "Adjust",
        help = "Open brightness and warmth controls.",
    },
    {
        id = "formulas",
        title = "Formulas",
        glyph = "∫",
        kind = "action",
        open_app = "formulas",
        subtitle = "Open",
        help = "Open the master-plan math compiler and live formula systems.",
    },
}

--- Pure: resolves `{ active, subtitle }` for a tile descriptor given a settings/env adapter `ctx`.
function QuickTiles.state(tile, ctx)
    ctx = ctx or {}
    if tile.kind == "bool_setting" then
        local on
        if tile.default then
            on = ctx.nilOrTrue and ctx.nilOrTrue(tile.key)
            if on == nil then on = true end
        else
            on = ctx.isTrue and ctx.isTrue(tile.key) or false
        end
        return { active = on and true or false, subtitle = on and (tile.on_label or "ON") or (tile.off_label or "OFF") }
    elseif tile.kind == "choice_pair" then
        local cur = ctx.read and ctx.read(tile.key)
        local on = (cur == tile.on_value)
        return { active = on, subtitle = on and tile.on_label or tile.off_label }
    elseif tile.kind == "wifi" then
        local on = ctx.wifiOn and ctx.wifiOn() or false
        return { active = on, subtitle = on and "ON" or "OFF" }
    elseif tile.kind == "night" then
        local on = ctx.isTrue and ctx.isTrue("night_mode") or false
        return { active = on, subtitle = on and "ON" or "OFF" }
    elseif tile.kind == "bounds" then
        local on = ctx.boundsOn and ctx.boundsOn() or false
        return { active = on, subtitle = on and "ON" or "OFF" }
    else
        return { active = false, subtitle = tile.subtitle or "Open" }
    end
end

--- Pure: toggles a tile descriptor using `ctx` callbacks. Returns new state table.
function QuickTiles.toggle(tile, ctx)
    ctx = ctx or {}
    if tile.kind == "bool_setting" then
        if tile.default then
            if ctx.flipNilOrTrue then ctx.flipNilOrTrue(tile.key) end
        else
            if ctx.flipNilOrFalse then ctx.flipNilOrFalse(tile.key) end
        end
    elseif tile.kind == "choice_pair" then
        local cur = ctx.read and ctx.read(tile.key)
        local nxt = (cur == tile.on_value) and tile.off_value or tile.on_value
        if ctx.save then ctx.save(tile.key, nxt) end
    elseif tile.kind == "wifi" then
        if ctx.broadcast then ctx.broadcast("ToggleWifi") end
    elseif tile.kind == "night" then
        if ctx.broadcast then ctx.broadcast("ToggleNightMode") end
    elseif tile.kind == "bounds" then
        if ctx.toggleBounds then ctx.toggleBounds() end
    elseif tile.kind == "action" then
        if tile.event and ctx.broadcast then
            ctx.broadcast(tile.event)
        elseif tile.open_app and ctx.openApp then
            ctx.openApp(tile.open_app)
        end
    end
    return QuickTiles.state(tile, ctx)
end

return QuickTiles
