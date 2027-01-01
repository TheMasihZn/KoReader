-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The keyboard's pages: the key that opens one stands in the same place there and brings back, the red stick and the button that closes the
-- keyboard are on every page, and the thumb's second page lies low, by the hand.
dofile(DIR .. "/pre.lua")
G_reader_settings:saveSetting("kos_keyboard_open", true)
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local UIManager, Screen, KbdPlace = require("ui/uimanager"), require("device").screen, require("apps/kos/kbdplace")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen.bb:writePNG(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
local function tap(r) UIManager:sendEvent(require("ui/event"):new("Gesture", { ges = "tap", time = require("ui/time").now(),
    pos = require("ui/geometry"):new{ x = math.floor(r.x + r.w / 2), y = math.floor(r.y + r.h / 2), w = 0, h = 0 } })) UIManager:forceRePaint() end
local function key(...)
    for _, row in ipairs(KbdPlace.keyboard.layout) do for _, k in ipairs(row) do
        for _, label in ipairs{ ... } do if k.label == label then return k.dimen:copy() end end
    end end
end
local function button(w, d)
    if type(w) ~= "table" or d > 9 then return end
    if type(w.text) == "string" and w.text:find("^∑") and w.dimen then return w.dimen:copy() end
    for i = 1, #w do local r = button(w[i], d + 1) if r then return r end end
end
local function same(a, b) return a and b and a.x == b.x and a.y == b.y end
local function controls(what) check(KbdPlace.keyboard:_stickRect() ~= nil, what .. ": the stick") end
local steps = { function() require("apps/kos/startpage").go() end, function() end }
for _, mode in ipairs{ "docked", "split", "apart", "floating", "reach" } do
    steps[#steps + 1] = function() KbdPlace.setMode(mode) end
    steps[#steps + 1] = function()
        local kb = KbdPlace.keyboard
        shot(mode .. "1")
        local go = key("⌥")
        tap(go) shot(mode .. "-signs")
        check(kb.symbolmode and same(go, key("⌥")), mode .. ": the key for the signs stays where it is") controls(mode .. " signs")
        tap(go) check(not kb.symbolmode, mode .. ": and brings back")
        if mode ~= "reach" then
            go = button(kb[1], 0)
            if kb.has_tex_keys and go then
                tap(go) shot(mode .. "-tex") controls(mode .. " ∑")
                check(kb.tex_page ~= nil and same(go, button(kb[1], 0)), mode .. ": ∑ stays where it is")
                tap(go) check(kb.tex_page == nil, mode .. ": and brings back")
            end
            return
        end
        go = key("…")
        if not go then return check(#kb.reach_dropped == 0, "one page holds all") end
        local st = kb:_stickRect()
        tap(go) shot("reach2") controls("second page")
        check(kb.reach_page == 2 and same(go, key("abc", "…")), "the key that turns the page stays where it is")
        check(same(st, kb:_stickRect()) and key("✕"), "the stick and ✕ too")
        local zero = key("0") or key("۰")
        check(zero and zero.y > st.y, "what the second page holds lies lower than the stick")
        tap(go)
        check((kb.reach_page or 1) == 1 and key("q") ~= nil and same(go, key("…")), "a second tap there brings the letters back")
        tap(key("⌥")) tap(go) tap(key("⌥"))
        check((kb.reach_page or 1) == 1 and key("q") ~= nil, "from the signs' second page back to the letters")
    end
end
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(0) end
    local ok, err = xpcall(steps[i], debug.traceback)
    if not ok then log("ERROR", tostring(err)) log(n .. " checks, " .. (failed + 1) .. " failed") return UIManager:quit(1) end
    UIManager:scheduleIn(0.5, step)
end
step()
