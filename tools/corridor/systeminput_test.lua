-- Tests of the phone-keyboard bridge (apps/kos/systeminput), no device needed:
--   luajit tools/corridor/systeminput_test.lua        (from the repository root)
package.path = "frontend/?.lua;" .. package.path

local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

-- settings stub
local settings = {}
G_reader_settings = {
    isTrue = function(_, k) return settings[k] == true end,
    nilOrTrue = function(_, k) return settings[k] == nil or settings[k] == true end,
}
-- scheduler stub: polls run when the test says so
local scheduled, later = {}, {} -- later: a second or more
package.loaded["ui/uimanager"] = {
    scheduleIn = function(_, s, fn) table.insert(s < 1 and scheduled or later, fn) end,
    unschedule = function(_, fn)
        for i = #scheduled, 1, -1 do if scheduled[i] == fn then table.remove(scheduled, i) end end
    end,
}
local function tick()
    local fns = scheduled; scheduled = {}
    for _, fn in ipairs(fns) do fn() end
end

local SI = require("apps/kos/systeminput")

-- utf8chars
check(#SI.utf8chars("سلام") == 4, "persian 4 chars")
check(#SI.utf8chars("aé€😀") == 4, "mixed widths")
check(#SI.utf8chars("") == 0, "empty")

-- parse
local st = SI.parse("12\t1\t0\thello\tworld\nline2")
check(st and st.seq == 12 and st.status == 1 and st.dels == 0, "parse header")
check(st and st.text == "hello\tworld\nline2", "parse keeps tabs/newlines in text")
check(SI.parse("junk") == nil, "parse junk")
check(SI.parse(nil) == nil, "parse nil")

-- plan
local function plan(...) local n, a = SI.plan(...); return n .. "|" .. a end
check(plan("", 0, "abc", 0) == "0|abc", "plain typing")
check(plan("abc", 0, "abd", 0) == "1|d", "autocorrect last char")
check(plan("helo", 0, "hello ", 0) == "1|lo ", "autocorrect word")
check(plan("abc", 0, "", 0) == "3|", "cleared")
check(plan("", 0, "", 2) == "2|", "backspace on empty field")
check(plan("ab", 0, "x", 1) == "3|x", "delete all, one more, type")
check(plan("سلا", 0, "سلام", 0) == "0|م", "persian append")
check(plan("سلام", 0, "سلم", 0) == "2|م", "persian middle delete")
check(plan("ab", 3, "ab", 3) == "0|", "no change")

-- session against a fake launcher and a fake InputText
local launcher = { seq = 0, status = 0, dels = 0, text = "", opened = 0, closed = 0 }
function launcher.set(text, dels, status)
    launcher.seq = launcher.seq + 1
    launcher.text = text
    if dels then launcher.dels = dels end
    if status then launcher.status = status end
end
SI.bridge = {
    available = function() return true end,
    open = function() launcher.opened = launcher.opened + 1; launcher.set("", 0, 1) end,
    state = function()
        return launcher.seq .. "\t" .. launcher.status .. "\t" .. launcher.dels .. "\t" .. launcher.text
    end,
    close = function() launcher.closed = launcher.closed + 1; launcher.status = 0 end,
}
local field = { chars = { "x", "y" } }
function field:addChars(s) for _, c in ipairs(SI.utf8chars(s)) do table.insert(self.chars, c) end end
function field:delChar() table.remove(self.chars) end
function field:value() return table.concat(self.chars) end
local kb = { visible = true }
function kb:isVisible() return self.visible end
function kb:hideKeyboard() self.visible = false end
function kb:showKeyboard() self.visible = true end
field.keyboard = kb

-- an old closed session in the launcher must not leak in
launcher.set("old text", 0, 2)
check(SI.open(field, {}) == true, "open")
check(launcher.opened == 1 and SI.isOpen(), "launcher opened")
check(kb.visible == true, "UniOS keyboard stays put (no re-tiling) while the phone keyboard is open")
tick()
check(field:value() == "xy", "old text ignored")
launcher.set("سل"); tick()
check(field:value() == "xyسل", "typed persian mirrored")
launcher.set("سلام"); tick()
check(field:value() == "xyسلام", "more typing")
tick()
check(field:value() == "xyسلام", "unchanged poll is a no-op")
launcher.set("", 0); tick()
check(field:value() == "xy", "cleared in phone field")
launcher.set("", 1); tick()
check(field:value() == "x", "backspace on empty deletes UniOS text")
launcher.set("ok", 1, 2); tick()
check(field:value() == "xok", "final text applied on Done")
check(not SI.isOpen() and launcher.closed == 1, "session closed after Done")
check(kb.visible == true, "UniOS keyboard still there after Done")
check(#scheduled == 0, "no polling after close")

-- "always" mode: UniOS's keyboard was never shown, and opening/closing never shows it
settings.keyboard_use_system_ime = true
kb.visible = false
SI.open(field, {})
launcher.set("z", nil, 2); tick()
check(field:value() == "xokz" and kb.visible == false, "always mode never shows UniOS keyboard")
settings.keyboard_use_system_ime = nil

-- the launcher makes room: UniOS's keyboard makes way, and a field that is built anew keeps the session
local now = 100
SI.now = function() return now end
SI.makesRoom = function() return true end
local function newField(text, hint) return { text = text, hint = hint, keyboard = kb, chars = SI.utf8chars(text),
    addChars = field.addChars, delChar = field.delChar, value = field.value } end
kb.visible = true
local before = newField("ab")
SI.open(before, {})
check(kb.visible == false, "room: UniOS's keyboard makes way")
launcher.set("c"); tick()
before.text = before:value()
SI.leave(before)
check(SI.isOpen(), "room: closed by the resize, the session waits")
launcher.set("cd"); tick()
check(before:value() == "abc", "room: nothing typed into the old field")
check(SI.adopt(newField("other")) == false, "room: another field is not taken")
local after = newField("abc")
check(SI.adopt(after), "room: the same field again")
tick()
check(after:value() == "abcd", "room: typed meanwhile, applied to the new field")
launcher.set("cd", nil, 2); tick()
check(not SI.isOpen() and kb.visible, "room: Done brings UniOS's keyboard back")
SI.open(after, {})
now = now + 5
SI.leave(after)
check(not SI.isOpen() and not kb.visible, "field closed by the user: session over, no keyboard")
SI.open(after, {})
SI.resized()
SI.leave(after)
for _, fn in ipairs(later) do fn() end
check(not SI.isOpen(), "room: no field came back, the session ends")
SI.makesRoom = function() return false end

-- no bridge: open says no, nothing changes
SI.bridge.available = function() return false end
check(SI.open(field, {}) == false and not SI.isOpen(), "no bridge, no session")
check(SI.showStrip() == true, "strip on by default")
settings.keyboard_system_ime_strip = false
check(SI.showStrip() == false, "strip can be turned off")

print(string.format("systeminput: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
