-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Shortcuts: everything we built, in one list, so nothing stays invisible.

Two kinds of things:
  * actions: every Dispatcher action a kos app or one of our plugins registered
    (Dispatcher:registeredActions() records which file registered it). Each shows the
    gestures that run it today; an action with no gesture is marked "only here".
  * automatic: things that run by themselves and have no button (the keyboard dock,
    corner long-press -> ALM, settings saved in Q, ...). Each says how to switch it, if it can be.

Stock KOReader plugins are left out (STOCK_PLUGINS, from upstream koreader/plugins).
Pure functions (tested without a screen in tools/corridor/shortcuts_test.lua):
Shortcuts.origin, isOurs, gestureLabel, gesturesByAction, build.
]]
local Shortcuts = {}

-- Upstream KOReader's own plugins (koreader/koreader master, plugins/). Everything else is ours.
Shortcuts.STOCK_PLUGINS = {}
for name in ([[SSH archiveviewer autodim autofrontlight autostandby autosuspend autoturn autowarmth
    batterystat bookshortcuts calibre coverbrowser coverimage docsettingtweak exporter externalkeyboard
    gestures hello hotkeys httpinspector japanese keepalive kosync movetoarchive newsdownloader opds
    perceptionexpander profiles qrclipboard readtimer statistics systemstat terminal texteditor
    timesync vocabbuilder wallabag]]):gmatch("%S+") do
    Shortcuts.STOCK_PLUGINS[name] = true
end

--- Where an action came from: "kos" (frontend/apps/kos), a plugin name, or "core".
function Shortcuts.origin(source)
    source = (source or ""):gsub("\\", "/")
    local plugin = source:match("plugins/([^/]+)%.koplugin/")
    if plugin then return plugin end
    if source:find("apps/kos/", 1, true) then return "kos" end
    return "core"
end

function Shortcuts.isOurs(origin)
    return origin == "kos" or (origin ~= "core" and not Shortcuts.STOCK_PLUGINS[origin])
end

local WHERE = { gesture_fm = "file browser", gesture_reader = "reader" }
local VERB = {
    tap = "Tap", hold = "Long-press", double_tap = "Double-tap", two_finger_tap = "Two-finger tap",
    one_finger_swipe = "Swipe", two_finger_swipe = "Two-finger swipe", spread = "Spread", pinch = "Pinch",
    rotate = "Rotate", multiswipe = "Multiswipe",
}

--- "hold_top_left_corner" -> "Long-press top left corner".
function Shortcuts.gestureLabel(ges)
    local verbs = {}
    for k in pairs(VERB) do verbs[#verbs + 1] = k end
    table.sort(verbs, function(a, b) return #a > #b end) -- longest prefix first
    for _, v in ipairs(verbs) do
        if ges == v then return VERB[v] end
        if ges:sub(1, #v + 1) == v .. "_" then
            return VERB[v] .. " " .. ges:sub(#v + 2):gsub("_", " ")
        end
    end
    return (ges:gsub("_", " "))
end

--- Gesture settings data ({gesture_fm = {ges = {action = ...}}, ...}) -> action -> { "Long-press ... (reader)", ... }.
function Shortcuts.gesturesByAction(data)
    local by = {}
    for _, mode in ipairs({ "gesture_fm", "gesture_reader" }) do
        local gestures = data and data[mode]
        if type(gestures) == "table" then
            local names = {}
            for ges in pairs(gestures) do names[#names + 1] = ges end
            table.sort(names)
            for _, ges in ipairs(names) do
                local actions = gestures[ges]
                if type(actions) == "table" then
                    for action in pairs(actions) do
                        if action ~= "settings" then
                            by[action] = by[action] or {}
                            table.insert(by[action], Shortcuts.gestureLabel(ges) .. " (" .. WHERE[mode] .. ")")
                        end
                    end
                end
            end
        end
    end
    return by
end

-- Things that run by themselves. `key`: G_reader_settings toggle (nil = always on); `default`: its default.
Shortcuts.AUTOMATIC = {
    { id = "dock", title = "Keyboard dock",
      what = "While the keyboard is open, everything else moves above it; nothing is drawn under it." },
    { id = "alm_corners", title = "Long-press any corner asks ALM", key = "kos_alm_corners", default = true,
      what = "All four corners, on every full screen and in windows. Off: each corner does what Settings > Gestures says." },
    { id = "q_settings", title = "Settings saved in Q", key = "q_settings_sync", default = true,
      what = "Every setting you change is written to Q and reaches every other Q (newest change wins, per setting)." },
    { id = "latex_everywhere", title = "LaTeX rendered everywhere", key = "latex_everywhere", default = true,
      what = "LaTeX in any text on screen is shown rendered; while typing, a strip above the keyboard shows it." },
    { id = "q_publish", title = "Q publishes this device", key = "q_publish", default = true,
      what = "Every 15 minutes, and on start and resume, this device tells Q what it has." },
    { id = "q_sync_asap", title = "Q syncs as soon as something changes", key = "q_sync_asap", default = true,
      what = "Local changes are shared and remote ones fetched right away." },
    { id = "popup_scale", title = "Pop-up window scaling",
      what = "In a small Android pop-up window, the keyboard and every screen scale down like a desktop app." },
}

--- Groups for the list: { {origin, title, items = { {name, title, ways, only_here, runnable}, ... }}, ... }.
-- actions: Dispatcher:registeredActions(); gestures: gesturesByAction() result.
function Shortcuts.build(actions, gestures)
    local groups, by_origin = {}, {}
    for _, a in ipairs(actions or {}) do
        local origin = Shortcuts.origin(a.source)
        if Shortcuts.isOurs(origin) then
            local g = by_origin[origin]
            if not g then
                g = { origin = origin, title = origin == "kos" and "UniOS" or origin, items = {} }
                by_origin[origin] = g
                table.insert(groups, g)
            end
            local ways = (gestures and gestures[a.name]) or {}
            table.insert(g.items, {
                name = a.name,
                title = a.title or a.name,
                ways = ways,
                only_here = #ways == 0,
                runnable = a.category == nil or a.category == "none",
            })
        end
    end
    table.sort(groups, function(x, y)
        if x.origin == "kos" then return y.origin ~= "kos" end
        if y.origin == "kos" then return false end
        return x.title:lower() < y.title:lower()
    end)
    for _, g in ipairs(groups) do
        table.sort(g.items, function(x, y) return tostring(x.title):lower() < tostring(y.title):lower() end)
    end
    return groups
end

--- Counts for the header: actions, actions with no gesture, groups.
function Shortcuts.counts(groups)
    local n, hidden = 0, 0
    for _, g in ipairs(groups) do
        for _, it in ipairs(g.items) do
            n = n + 1
            if it.only_here then hidden = hidden + 1 end
        end
    end
    return n, hidden, #groups
end

return Shortcuts
