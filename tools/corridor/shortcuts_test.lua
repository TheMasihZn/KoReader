-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What we built (frontend/apps/kos/shortcuts.lua): origins, gesture labels, the grouped list.
Run from the repo root:  lua tools/corridor/shortcuts_test.lua
]]
local pass, fail = 0, 0
local function check(ok, what)
    if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end
end

local S = dofile("frontend/apps/kos/shortcuts.lua")

check(S.origin("@plugins/alm.koplugin/main.lua") == "alm", "plugin origin")
check(S.origin("@C:\\ko\\plugins\\formulas.koplugin\\main.lua") == "formulas", "plugin origin (Windows path)")
check(S.origin("@frontend/apps/kos/services.lua") == "kos", "kos origin")
check(S.origin("@frontend/apps/reader/modules/readerfooter.lua") == "core", "core origin")
check(S.isOurs("alm") and S.isOurs("kos") and not S.isOurs("statistics") and not S.isOurs("core"), "ours vs stock")

check(S.gestureLabel("hold_top_left_corner") == "Long-press top left corner", "hold label")
check(S.gestureLabel("two_finger_tap_top_right_corner") == "Two-finger tap top right corner", "longest prefix wins")
check(S.gestureLabel("one_finger_swipe_left_edge_down") == "Swipe left edge down", "swipe label")

local by = S.gesturesByAction({
    gesture_fm = { hold_top_left_corner = { alm_ask = true }, tap_left_bottom_corner = { toggle_frontlight = true } },
    gesture_reader = { hold_bottom_right_corner = { alm_ask = true, settings = { order = {} } } },
})
check(by.alm_ask and #by.alm_ask == 2 and by.alm_ask[1] == "Long-press top left corner (file browser)"
      and by.alm_ask[2] == "Long-press bottom right corner (reader)", "alm_ask runs from two corners")
check(by.settings == nil, "the 'settings' entry of a gesture is not an action")

local groups = S.build({
    { name = "alm_ask", title = "ALM: ask", category = "none", source = "@plugins/alm.koplugin/main.lua" },
    { name = "show_formulas", title = "Formulas", category = "none", source = "@plugins/formulas.koplugin/main.lua" },
    { name = "book_statistics", title = "Statistics", category = "none", source = "@plugins/statistics.koplugin/main.lua" },
    { name = "kos_service_mic", title = "Microphone", category = "none", source = "@frontend/apps/kos/services.lua" },
    { name = "set_level", title = "Level", category = "absolutenumber", source = "@plugins/alm.koplugin/main.lua" },
}, by)
check(#groups == 3 and groups[1].origin == "kos" and groups[2].origin == "alm" and groups[3].origin == "formulas",
      "kos first, then plugins A-Z, stock left out")
local alm = groups[2].items
check(alm[1].name == "alm_ask" and not alm[1].only_here and #alm[1].ways == 2 and alm[1].runnable, "ALM ask: 2 gestures, runnable")
check(alm[2].name == "set_level" and alm[2].only_here and not alm[2].runnable, "action needing a value is not run from a tap")
local n, hidden, ng = S.counts(groups)
check(n == 4 and hidden == 3 and ng == 3, "counts: 4 actions, 3 with no gesture, 3 groups")

local ids = {}
for _, a in ipairs(S.AUTOMATIC) do ids[a.id] = a end
check(ids.dock and ids.alm_corners and ids.q_settings and ids.q_settings.key == "q_settings_sync", "automatic list covers dock, corners, settings in Q")

print(string.format("shortcuts_test: %d checks, %d failures", pass + fail, fail))
if fail > 0 then os.exit(1) end
