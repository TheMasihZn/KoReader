-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The lyrics window (apps/kos/listenwindow.lua): English and Persian, the word being said at the end of its line, above an open
-- keyboard and moving with it, scrolled by voice, a touch in it kept from the window below, ✕ closes it.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Geom = require("ui/geometry")
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
G_reader_settings:saveSetting("q_root", os.getenv("HOME") .. "/Q")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local L = require("apps/kos/listenwindow")
local st = { lines = { { text = "Today I want to try the new keyboard" }, { text = "and the LaTeX keys with my own keys" } },
    interim = "the microphone should give the sound to other apps" }
local dialog, below_tapped
local function win() return L.widget end
local function inside(d) return d.y >= 0 and d.x >= 0 and d.x + d.w <= Screen:getWidth() and d.y + d.h <= Screen:getHeight() end
local function accentAt(d) -- where the marked word is painted: the share of the row's width left of its middle
    local bb = Screen.bb
    local y = d.y + d.h - 1
    -- find the line being said: the accent's colour in the window's lower half
    local c = require("apps/kos/winstyle")
    local want = c.color(c.palette(c.dark()).accent)
    local first, last
    for yy = d.y + math.floor(d.h / 3), y do
        for x = d.x, d.x + d.w - 1, 2 do
            local px = bb:getPixel(x, yy)
            local r, g, b = px:getR(), px:getG(), px:getB()
            local wr, wg, wb = want:getR(), want:getG(), want:getB()
            if math.abs(r - wr) + math.abs(g - wg) + math.abs(b - wb) < 30 then
                first = math.min(first or x, x)
                last = math.max(last or x, x)
            end
        end
    end
    return first and ((first + last) / 2 - d.x) / d.w
end
local steps = {
    function()
        dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "" }
        UIManager:show(dialog)
        -- what lies under the window notices a tap
        local orig = dialog.onGesture
        dialog.onGesture = function(self, ges) if ges.ges == "tap" then below_tapped = true end return orig and orig(self, ges) end
        L.open{ state = st, yielded = function() return false end }
    end,
    function()
        shot("english")
        local d = win().dimen
        check(inside(d), "on the screen")
        local at = accentAt(d)
        check(at and at > 0.5, "English: the word being said at the right end: " .. tostring(at))
        check(d.w <= Screen:getWidth(), "never wider than the screen")
        dialog:onShowKeyboard()
    end,
    function()
        L.refresh()
        local d, kb = win().dimen, require("apps/kos/kbdplace").get()
        shot("keyboard")
        check(not (kb.visible and kb.rect) or d.y + d.h <= kb.rect.y, "above the open keyboard: " .. (d.y + d.h) .. " " .. tostring(kb.rect and kb.rect.y))
        dialog:onCloseKeyboard()
    end,
    function()
        L.refresh()
        local d = win().dimen
        check(inside(d), "keyboard closed: back down, on the screen")
        st.lines = { { text = "امروز می‌خواهم کیبورد تازه را امتحان کنم" } }
        st.interim = "میکروفون باید صدا را به برنامه‌های دیگر بدهد"
        L.refresh()
    end,
    function() -- by voice, through the files the speech engine writes
        local VL = require("apps/kos/voicelyrics")
        local root = os.getenv("HOME") .. "/Q"
        local before = { lines = st.lines, interim = st.interim }
        st.lines, st.interim, st.file_offset = {}, nil, 0
        for i = 1, 12 do VL.pushLine(st, "Sentence " .. i .. (i == 9 and " is a long one that needs more than a single row of this small window to be read from its beginning to its end" or "")) end
        VL.pushLine(st, "امروز هوا خوب است")
        os.execute("mkdir -p '" .. root .. "/voice'")
        local function say(text, raw)
            local f = io.open(root .. "/voice/transcript.jsonl", "ab")
            f:write('{"text":"' .. text .. '"' .. (raw and ',"raw":"' .. raw .. '"' or "") .. '}\n')
            f:close()
            VL.pollFeed(root, st)
        end
        say("history") -- the first look starts at the end
        local function last() local r = win().rows return r and r[#r].text end
        check(not win().rows, "it follows the speech")
        say("Up.")
        check(last() and #st.lines == 13, "up scrolls and is not written: " .. tostring(last()) .. " " .. #st.lines)
        shot("up")
        check(inside(win().dimen), "scrolled: on the screen")
        local stays = last()
        say("something new")
        check(#st.lines == 14 and last() == stays, "a new sentence is written, what is read stays")
        say("Up.", "Up up.")
        check(last() ~= stays, "what was tidied away counts: further up")
        say("برو اول")
        check(win().rows[1].text == "Sentence 1" and #win().rows == 4, "to the top, in Persian")
        shot("top")
        require("apps/kos/voicecommands").state.dictation = false
        say("دو خط پایین")
        check(win().rows[1].text == "Sentence 3", "two rows down, also while writing is off")
        require("apps/kos/voicecommands").state.dictation = true
        say("go to the end")
        check(not win().rows and #st.lines == 14, "to the end: it follows the speech again")
        say("Up.")
        L.close()
        say("up")
        check(#st.lines == 15, "window closed: up is ordinary speech")
        L.open{ state = st }
        check(not win().rows, "opened again: it follows the speech")
        st.lines, st.interim = before.lines, before.interim
        L.refresh()
    end,
    function()
        shot("persian")
        local d = win().dimen
        local at = accentAt(d)
        check(at and at < 0.5, "Persian: the word being said at the left end: " .. tostring(at))
        below_tapped = false
        local pos = Geom:new{ x = d.x + math.floor(d.w / 2), y = d.y + math.floor(d.h / 2), w = 0, h = 0 }
        UIManager:sendEvent(require("ui/event"):new("Gesture", { ges = "tap", pos = pos }))
        check(L.isOpen() and not below_tapped, "a tap in the window stays in it")
        local a = win().close_area
        UIManager:sendEvent(require("ui/event"):new("Gesture", { ges = "tap", pos = Geom:new{ x = a.x + math.floor(a.w / 2), y = a.y + math.floor(a.h / 2), w = 0, h = 0 } }))
    end,
    function()
        check(not L.isOpen(), "✕ closes it")
        check(not below_tapped, "and the tap on ✕ stays in it too")
    end,
}
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    UIManager:scheduleIn(0.7, function()
        local ok, err = xpcall(steps[i], debug.traceback)
        if not ok then check(false, err) end
        step()
    end)
end
step()
