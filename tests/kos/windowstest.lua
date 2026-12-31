-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- texlua or luajit, from the repository root: tests/kos/windowstest.lua
local R = dofile("frontend/apps/kos/resources.lua")
local T = dofile("frontend/apps/kos/threefinger.lua")
local S = dofile("frontend/apps/kos/subscreen.lua")
local n = 0
local function check(c, m) n = n + 1; assert(c, m) end

-- resources: the space decides, not the device
local phone, tablet = R.describe(411, 900, 420, "fa_IR"), R.describe(900, 700, 160, "en")
check(phone.width == "compact" and phone.height == "expanded" and phone.orientation == "portrait" and phone.dpi == "high")
check(phone.lang == "fa" and phone.region == "IR" and phone.direction == "rtl")
check(tablet.width == "expanded" and tablet.region == nil and tablet.direction == "ltr" and tablet.orientation == "landscape")
check(R.describe(100, 100, 160, "C").lang == "en" and R.describe(100, 100, nil, nil).lang == "en")
local v = { { "default" }, { "wide", width = "expanded" }, { "rtl", direction = "rtl" }, { "rtl narrow", direction = "rtl", width = "compact" },
    { "Iran", region = "IR", width = "expanded" } }
check(R.pick(v, phone) == "rtl narrow" and R.pick(v, tablet) == "wide")
check(R.pick(v, R.describe(700, 700, 160, "de")) == "default")
check(R.pick(v, R.describe(900, 700, 160, "fa_IR")) == "Iran", "region before direction")
check(R.pick({ { 1, lang = "it" } }, phone) == nil)

-- three fingers
local function down(...) local t = {} for i, p in ipairs{ ... } do t[i] = { slot = i, id = i, x = p[1], y = p[2] } end return t end
local s = {}
check(T.track(s, down({ 0, 0 }, { 100, 0 })) == false, "two fingers are the detector's")
local keep, phase, x, _, scale = T.track(s, down({ 0, 0 }, { 200, 0 }, { 100, 200 }))
check(keep and phase == "start" and x == 100 and scale == 1)
keep, phase, _, _, scale = T.track(s, down({ 50, 50 }, { 150, 50 }, { 100, 150 }))
check(keep and phase == "move" and scale < 0.6 and scale > 0.4, "together")
keep, phase, _, _, scale = T.track(s, { { slot = 1, id = -1 } })
check(keep and phase == "end" and scale < 0.6, "ends with the first finger up")
check(select(2, T.track(s, { { slot = 2, id = 2, x = 500, y = 500 } })) == nil, "the rest means nothing")
check(T.track(s, { { slot = 2, id = -1 }, { slot = 3, id = -1 } }) == true)
check(T.track(s, down({ 5, 5 })) == false, "normal again")

-- a touch in a part of the screen
local g = { ges = "pan", pos = { x = 150, y = 60 }, start_pos = { x = 90, y = 60 } }
local t = S.translate(g, { x = 100, y = 50, w = 100, h = 100 })
check(t.pos.x == 50 and t.pos.y == 10 and t.start_pos.x == -10 and g.pos.x == 150)
check(S.translate(g, { x = 0, y = 0, w = 100, h = 100 }) == nil, "outside")
print("windowstest: " .. n .. " checks ok")
