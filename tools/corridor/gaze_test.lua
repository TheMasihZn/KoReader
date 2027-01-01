-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- What the eyes ask of UniOS (apps/kos/gaze.lua), without a screen. Run by tools/corridor/test.lua, or alone:
--     luajit tools/corridor/gaze_test.lua
package.path = "frontend/?.lua;" .. package.path

local function run(check)
    -- stand-ins, put back afterwards
    local names = { "gettext", "ffi/util", "ui/uimanager", "ui/widget/notification", "ui/widget/confirmbox", "apps/kos/actions", "apps/kos/appregistry",
        "apps/kos/pointer", "apps/kos/home", "apps/kos/screentext", "apps/kos/triggers", "apps/kos/thumbinput", "apps/kos/gaze" }
    local kept = {}
    for _, n in ipairs(names) do kept[n] = package.loaded[n] package.loaded[n] = nil end
    local did, shown, dir = {}, {}, os.tmpname()
    os.remove(dir) os.execute("mkdir -p '" .. dir .. "/gaze'")
    local L = package.loaded
    L["gettext"] = function(s) return s end
    L["ffi/util"] = { template = function(s, a, b) return (s:gsub("%%1", function() return tostring(a) end):gsub("%%2", function() return tostring(b) end)) end }
    L["ui/uimanager"] = { show = function(_, w) shown[#shown + 1] = w end }
    L["ui/widget/notification"] = { new = function(_, o) return o end }
    L["ui/widget/confirmbox"] = { new = function(_, o) return o end }
    L["apps/kos/actions"] = { get = function(id) return { title = id } end, register = function(r) L["apps/kos/actions"].group = r end,
        run = function(id) if id == "system.nothing" then return false, "no" end did[#did + 1] = id return true end }
    L["apps/kos/appregistry"] = { getApps = function() return { { id = "music" }, { id = "own", tap_only = true } } end }
    L["apps/kos/pointer"] = { moveTo = function(x, y, by) did[#did + 1] = x .. "," .. y .. " " .. by end }
    L["apps/kos/home"] = { get = function() return dir end }
    L["apps/kos/screentext"] = { scan = function() return {} end, under = function(_, x) return x == 5 and { text = "word" } or nil end }
    L["apps/kos/triggers"] = { emit = function(m, s) did[#did + 1] = m .. ":" .. s end }
    L["apps/kos/thumbinput"] = { drawn = function(p) did[#did + 1] = "points " .. #p return p[1][1] == 1 end }
    local ok, err = pcall(function()
        local G = require("apps/kos/gaze")
        local function order(what, words, x) did, shown = {}, {} return G.order(("kos:gaze\n%s\n%d\n-7\nL\n%s"):format(what, x or 5, words)) end
        check(order("do", "system.back") and did[1] == "5,-7 gaze" and did[2] == "system.back", "the pointer goes there, then it is done")
        check(order("do", "system.nothing") and shown[1].text == "no", "why it did not work is said")
        for _, id in ipairs{ "action.poweroff", "action.reboot", "system.erase", "app.own" } do
            order("do", id)
            check(#did == 1 and shown[1].ok_callback, id .. " waits for a finger")
            shown[1].ok_callback()
            check(did[2] == id, id .. " after the yes")
        end
        order("do", "app.music")
        check(did[2] == "app.music" and #shown == 0, "a program opens at once")
        order("signal", "gazeUp")
        check(did[2] == "camera:gazeUp", "a signal goes to the triggers")
        local f = io.open(dir .. "/gaze/hello.lua", "w")
        f:write("local g = ... g.show(g.text .. g.x .. g.drawn) g.run('app.music')") f:close()
        order("script", "hello")
        check(shown[1].text == "word5L" and did[2] == "app.music", "a script gets the word under the eyes and what UniOS can do")
        order("script", "../hello")
        check(shown[1].text:find("only a name", 1, true), "a script lies in its folder only")
        order("script", "missing")
        check(#shown == 1, "a missing script is said")
        order("letter", "1,2 3,-4")
        check(did[2] == "points 2" and #shown == 0, "an own character")
        order("letter", "9,2 3,-4")
        check(#shown == 1, "an unknown drawing is said")
        check(not G.order("kos:gaze\nx") and not G.order("kos:pick/1"), "nonsense is no order")
        -- the fingerprint sensor: two buttons and a page behind them
        local b1, b2 = { x = 100, y = 100, w = 100, h = 100 }, { x = 300, y = 100, w = 100, h = 100 }
        local things = { w = 1000, h = 2000, { kind = "button", button = { x = 0, y = 0, w = 1000, h = 2000 } }, { kind = "text", x = 200, y = 100, w = 90, h = 90 },
            { kind = "button", button = b1 }, { kind = "icon", x = b2.x, y = b2.y, w = b2.w, h = b2.h } }
        local x, y = G.aim(things, 170, 220, 160, 5e5)
        check(x == 170 and y == 175, "the nearest button, at its nearest place")
        check(select(1, G.aim(things, 290, 150, 160, 5e5)) == 325, "the other one")
        check(G.aim(things, 800, 1500, 160, 5e5) == nil, "nothing near is nothing")
        L["apps/kos/screentext"].scan = function() return things end
        local P = L["apps/kos/pointer"]
        P.click = function(n) did[#did + 1] = "click " .. n return true end
        P.hold = function() did[#did + 1] = "hold" return true end
        local top
        L["ui/uimanager"].getTopmostVisibleWidget = function() return top end
        did = {} G.order("kos:gaze\nclick\n170\n220\n\n2 160")
        check(did[1] == "170,175 gaze" and did[2] == "click 2", "a double click on what is looked at")
        did = {} G.order("kos:gaze\nclick\n800\n1500\n\n3 160")
        check(did[1] == "800,1500 gaze" and did[2] == "hold", "a long click where nothing is")
        top = { ok_callback = true, ok_text = "Yes", } things[4].text = "Yes"
        did, shown = {}, {} G.order("kos:gaze\nclick\n340\n150\n\n1 160")
        check(#did == 0 and #shown == 1, "a yes wants the finger itself")
        G.order("kos:gaze\nclick\n150\n150\n\n1 160")
        check(did[2] == "click 1", "anything else beside it does not")
        did = {} G.order("kos:gaze\nclick\n252\n150\n\n0 160")
        check(#did == 1 and did[1] == "175,150 gaze", "what would be pressed is only shown, and stays in the middle between two")
        G.register()
        check(#L["apps/kos/actions"].group.list == 3, "Gaze among the actions")
    end)
    check(ok, "gaze: " .. tostring(err))
    os.execute("rm -r '" .. dir .. "'")
    for _, n in ipairs(names) do package.loaded[n] = kept[n] end
end

if arg and arg[0] and arg[0]:find("gaze_test", 1, true) then
    local bad, n = 0, 0
    run(function(ok, msg) n = n + 1; if not ok then bad = bad + 1; print("FAIL: " .. msg) end end)
    print(("%d checks, %d failed"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
return run
