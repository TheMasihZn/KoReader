-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Checks for frontend/apps/kos/quicktiles.lua (Android quick settings tiles). Run by tools/corridor/test.lua:
    dofile("tools/corridor/quicktiles_test.lua")(check)
]]
return function(check)
    local QT = dofile("frontend/apps/kos/quicktiles.lua")
    local store, sent, applied = {}, {}, 0
    local plugins_on = { q = true, terminal = true, gemma = false }
    local loaded = { q = true, terminal = true }
    local ctx = {
        isTrue = function(k) return store[k] == true end,
        nilOrTrue = function(k) return store[k] == nil or store[k] == true end,
        read = function(k) return store[k] end,
        save = function(k, v) store[k] = v end,
        del = function(k) store[k] = nil end,
        broadcast = function(e)
            sent[#sent + 1] = e
            if e == "ToggleNightMode" then store.night_mode = not store.night_mode end
        end,
        has = function(need) return need ~= "gsensor" end,
        wifiOn = function() return false end,
        frontlight = function() return 42 end,
        pluginEnabled = function(n) return plugins_on[n] end,
        pluginLoaded = function(n) return loaded[n] or false end,
        setPluginEnabled = function(n, on) plugins_on[n] = on end,
        applyScaling = function() applied = applied + 1 end,
    }
    local plugins = {
        { name = "q", fullname = "Q", has_app = false },
        { name = "terminal", fullname = "Terminal", has_app = true },
        { name = "gemma", fullname = "Gemma" },
        { name = "quicktoggles", fullname = "Quick Toggles" },
    }
    local cat = QT.catalog(ctx, plugins)
    local function tile(id) return QT.byId(cat, id) end

    -- the requested tiles exist, each with icon, label and long-press target
    for _, id in ipairs({ "night", "back", "dock_keyboard", "wifi", "frontlight", "q_sync", "rotation",
                          "text_size", "ui_size", "plugins" }) do
        local t = tile(id)
        check(t ~= nil, "tile " .. id .. " exists")
        if t then
            check(type(t.icon) == "string" and t.icon ~= "" and t.title ~= "", "tile " .. id .. " has icon and label")
            check(QT.settingsTarget(t) ~= nil, "tile " .. id .. " has a long-press target")
        end
    end
    check(tile("plugin:quicktoggles") == nil, "the panel can't switch itself off")
    check(tile("plugin:terminal").settings.app == "terminal", "plugin with an app: long-press opens it")
    check(tile("plugin:q").settings.menu == "Plugin management", "plugin without an app: long-press opens plugin management")

    -- every icon a built-in tile names is shipped
    for _, t in ipairs(QT.TILES) do
        local f = io.open("resources/icons/mdlight/" .. t.icon .. ".svg", "r")
        check(f ~= nil, "icon " .. t.icon .. " exists")
        if f then f:close() end
    end

    -- needs: a device without frontlight gets no Light tile
    local noFl = QT.catalog({ has = function(n) return n ~= "frontlight" end }, {})
    check(QT.byId(noFl, "frontlight") == nil, "no frontlight: no Light tile")

    -- bool with default on: really writes the setting
    local dock = tile("dock_keyboard")
    check(QT.state(dock, ctx).active and QT.state(dock, ctx).value == "On", "dock starts On (filled)")
    local st = QT.toggle(dock, ctx)
    check(store.dock_keyboard == false and not st.active and st.value == "Off", "dock tap writes false: Off (outlined)")
    QT.toggle(dock, ctx)
    check(store.dock_keyboard == true, "dock tap again writes true")

    -- Q sync broadcasts so the plugin stops/starts its timer
    local q = tile("q_sync")
    QT.toggle(q, ctx)
    check(store.q_publish == false and sent[#sent] == "KosQPublishChanged", "Q sync off: saved and announced")
    check(QT.state(q, ctx).value == "Paused", "Q sync state line says Paused")

    -- night via event
    QT.toggle(tile("night"), ctx)
    check(sent[#sent] == "ToggleNightMode" and QT.state(tile("night"), ctx).active, "night tap toggles night mode")

    -- back cycles prompt -> always -> leave -> disable -> prompt; outlined only when disabled
    local back = tile("back")
    check(QT.state(back, ctx).value == "Asks" and QT.state(back, ctx).active, "back default: Asks")
    local seen = {}
    for i = 1, 4 do QT.toggle(back, ctx); seen[i] = store.back_to_exit end
    check(table.concat(seen, ",") == "always,leave,disable,prompt", "back cycles all four values")
    store.back_to_exit = "disable"
    check(not QT.state(back, ctx).active and QT.state(back, ctx).value == "Off", "back disabled is outlined")

    -- sizes cycle, 100% is stored as nil (scaling's default), scaling is re-applied
    local ts = tile("text_size")
    check(QT.state(ts, ctx).value == "100%" and not QT.state(ts, ctx).active, "text size 100% is the off look")
    QT.toggle(ts, ctx)
    check(store.kos_text_scale == 115 and applied == 1, "text size 100 -> 115, scaling applied")
    store.kos_text_scale = 85
    QT.toggle(ts, ctx)
    check(store.kos_text_scale == nil and applied == 2, "text size back to 100 deletes the setting")

    -- rotation without sensor = lock_rotation; with one = Android's auto-rotate
    local rot = tile("rotation")
    QT.toggle(rot, ctx)
    check(store.lock_rotation == true and QT.state(rot, ctx).value == "Locked", "rotation lock writes lock_rotation")
    local gctx = { has = function() return true end, isTrue = function() return false end,
                   broadcast = function(e) sent[#sent + 1] = e end }
    QT.toggle(rot, gctx)
    check(sent[#sent] == "ToggleGSensor" and QT.state(rot, gctx).value == "Auto-rotate", "with a sensor: auto-rotate")

    -- frontlight is an action with a value
    local fl = QT.state(tile("frontlight"), ctx)
    check(fl.value == "42%" and fl.tone == "action", "light shows its percent")
    local _, eff = QT.toggle(tile("frontlight"), ctx)
    check(eff == "opened" and sent[#sent] == "ShowFlDialog", "light tap opens the light dialog")

    -- plugins: switching takes a restart, and the state line says so
    local _, e1 = QT.toggle(tile("plugin:terminal"), ctx)
    check(plugins_on.terminal == false and e1 == "restart", "disable terminal: restart reported")
    local s2, e2 = QT.toggle(tile("plugin:gemma"), ctx)
    check(plugins_on.gemma == true and s2.value == "On after restart" and e2 == "restart", "enable gemma: On after restart")

    -- layout: defaults, edit, save, reload
    local lay = QT.layout(cat, nil)
    check(lay.shown[1].id == "wifi" and lay.shown[2].id == "night", "default order starts Wi-Fi, Night")
    local function where(list, id) for i, t in ipairs(list) do if t.id == id then return i end end end
    check(where(lay.pool, "plugin:q") and where(lay.pool, "bounds") and not where(lay.shown, "bounds"),
        "plugin and debug tiles start in the add pool")
    check(QT.move(lay, "back", 1) and lay.shown[1].id == "back" and lay.shown[2].id == "wifi", "move Back to first")
    check(QT.hide(lay, "night") and lay.pool[1].id == "night" and not where(lay.shown, "night"), "hide Night")
    check(QT.add(lay, "plugin:q", 2) and lay.shown[2].id == "plugin:q", "add the Q plugin tile at 2")
    local saved = QT.serialize(lay)
    check(saved.hidden.night == true and saved.hidden.bounds == nil, "only tiles the user hid are stored as hidden")
    local again = QT.layout(cat, saved)
    check(again.shown[1].id == "back" and again.shown[2].id == "plugin:q" and not where(again.shown, "night"),
        "saved layout comes back the same")
    local cat2 = {}
    for _, t in ipairs(cat) do cat2[#cat2 + 1] = t end
    cat2[#cat2 + 1] = { id = "brand_new", title = "New", icon = "x", kind = "bool", key = "nk" }
    local l2 = QT.layout(cat2, saved)
    check(l2.shown[#l2.shown].id == "brand_new", "new tiles are appended")
    local gone = QT.serialize(QT.layout({}, saved), saved)
    check(gone.hidden.night == true, "hidden tiles survive while unavailable")
    check(not QT.move(lay, "nope", 1) and not QT.hide(lay, "nope") and not QT.add(lay, "nope"), "unknown ids are refused")

    -- grid: unfolded Fold (1812 px at ~2.34 px/dp) 4 columns, cover screen 2; bar has its own strip
    local g = QT.grid(1812, 2000, 2.34, 30)
    check(g.cols == 4, "unfolded Fold: 4 columns, got " .. g.cols)
    check(g.pad * 2 + g.cols * g.tile_w + (g.cols - 1) * g.gap <= 1812, "tiles fit the width")
    check(g.rows * g.tile_h + (g.rows - 1) * g.gap <= g.grid_h, "tiles fit above the bottom bar")
    check(g.grid_h + g.gap + g.bar_h + 2 * g.pad <= 2000, "grid and bar do not overlap")
    check(QT.grid(904, 2000, 2.625, 20).cols == 2, "cover screen: 2 columns")
    local on = QT.grid(720, 1550, 1.25, 24, nil, 50)
    check(on.gap == 0 and on.pad == 0 and on.tile_w % 50 == 0 and on.tile_h == 100 and on.cols * on.tile_w <= 720, "tiles stand on the lines of the grid")
    local small = QT.grid(800, 500, 2.0, 20)
    check(small.pages > 1, "a short window pages the tiles")
    local list = {}
    for i = 1, 20 do list[i] = i end
    check(QT.page(list, small, 2)[1] == small.per_page + 1, "page 2 starts after page 1")
    local _, clamped = QT.page(list, small, 99)
    check(clamped == small.pages, "page number is clamped")
end
