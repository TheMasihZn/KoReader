-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
What the eyes ask of UniOS. The eyes themselves, the ring and the person's rules (Q/gaze/gaze.txt) are Android's part
(IntellijCommunityAndroid, module gaze: GazeDo.kt); a step that UniOS does itself arrives here through device.lua:

    kos:gaze\n<what>\n<x>\n<y>\n<drawn>\n<words>

    do      an id of apps/kos/actions.lua: system.back, app.<id> (every program and plugin), action.<KOReader action> …
    script  Q/gaze/<name>.lua; it gets { x, y, drawn, text, run, show }: text is the word under the eyes
    signal  a symbol for apps/kos/triggers.lua, as "camera"
    letter  "x,y x,y …": a drawing no rule knows; it may be one of the person's own characters

The pointer goes to where one looked first, so that "do system.click" clicks there.
An eye is never a yes: what can't be undone, and programs that start on a tap only, ask first.
]]

local _ = require("gettext")
local T = require("ffi/util").template

local Gaze = {}

function Gaze.parse(text)
    local what, x, y, drawn, words = tostring(text):match("^kos:gaze\n(%l+)\n(%-?%d+)\n(%-?%d+)\n([^\n]*)\n([^\n]*)")
    if not what then return nil end
    return { what = what, x = tonumber(x), y = tonumber(y), drawn = drawn, words = words }
end

function Gaze.points(s)
    local out = {}
    for x, y in tostring(s):gmatch("(%-?%d+),(%-?%d+)") do out[#out + 1] = { tonumber(x), tonumber(y) } end
    return out
end

local FINAL = { "poweroff", "power_off", "reboot", "restart", "exit", "suspend", "delete", "erase", "remove", "reset", "clear", "wipe", "trash", "forget", "uninstall" }
--- Does this action need a finger?
function Gaze.needsYes(id)
    local s = tostring(id):lower()
    if s:match("^app%.") or s:match("^android%.") then return false end
    for _i, w in ipairs(FINAL) do if s:find(w, 1, true) then return true end end
    return false
end

local function UI() return require("ui/uimanager") end
local function say(text) UI():show(require("ui/widget/notification"):new{ text = text }) end

function Gaze.act(id)
    local Actions = require("apps/kos/actions")
    local function go()
        local ok, why = Actions.run(id)
        if not ok then say(why or _("That didn't work.")) end
    end
    local ask = Gaze.needsYes(id)
    local app = id:match("^app%.(.+)$")
    if app then
        for _i, a in ipairs(require("apps/kos/appregistry"):getApps()) do if a.id == app and a.tap_only then ask = true end end
    end
    if not ask then return go() end
    local a = Actions.get(id)
    UI():show(require("ui/widget/confirmbox"):new{ text = T(_("Your eyes chose “%1”. Do it?"), a and a.title or id), ok_text = _("Yes"), ok_callback = go })
end

--- The word under a place of the screen, "" when there is none.
local function under(x, y)
    local ok, word = pcall(function()
        local ScreenText = require("apps/kos/screentext")
        local w = ScreenText.under(ScreenText.scan(), x, y)
        return w and (w.text or w.word)
    end)
    return ok and type(word) == "string" and word or ""
end

function Gaze.script(o)
    if not o.words:match("^[^/\\%.]+$") then return false, _("A script is only a name.") end
    local file = require("apps/kos/home").get() .. "/gaze/" .. o.words .. ".lua"
    local f, why = loadfile(file)
    if not f then return false, why end
    local ok, err = pcall(f, { x = o.x, y = o.y, drawn = o.drawn, text = under(o.x, o.y), run = Gaze.act, show = say })
    return ok, err and tostring(err)
end

--- Called from device.lua when UniOS comes to the front with an order.
function Gaze.order(text)
    local o = Gaze.parse(text)
    if not o then return false end
    require("apps/kos/pointer").moveTo(o.x, o.y, "gaze")
    if o.what == "do" then
        Gaze.act(o.words)
    elseif o.what == "script" then
        local ok, why = Gaze.script(o)
        if not ok then say(T(_("Script %1: %2"), o.words, why or "?")) end
    elseif o.what == "signal" then
        require("apps/kos/triggers").emit("camera", o.words)
    elseif o.what == "letter" then
        if not require("apps/kos/thumbinput").drawn(Gaze.points(o.words)) then
            say(T(_("Your eyes drew %1. No shortcut and no character of yours is like that."), o.drawn))
        end
    end
    return true
end

local function screen(name)
    return function()
        if require("apps/kos/claudeprograms").screen("zn.masih.gaze." .. name, {}) then return true end
        return false, _("This works on the phone only.")
    end
end

--- Gaze among everything UniOS can do: for drawn characters, buttons, the voice and the model.
function Gaze.register()
    require("apps/kos/actions").register{ group = "gaze", title = _("Gaze"), list = {
        { "here", _("Where I look"), "kos.menu.press", _("Does what your eyes' shortcuts say for a button, where you look."), screen("ButtonActivity") },
        { "shortcuts", _("Shortcuts of my eyes"), "kos.menu.edit", _("Shows the shortcuts of your eyes, to switch or write them."), screen("RulesActivity") },
        { "settings", _("Gaze settings"), "kos.menu.setting", _("Switches Gaze on or off and chooses how it looks."), screen("GazeActivity") },
    } }
end

return Gaze
