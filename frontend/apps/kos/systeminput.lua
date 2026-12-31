-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The phone's own keyboard for UniOS text fields.

UniOS draws its own keyboard, so the phone's input method (Gboard, Samsung Keyboard,
voice typing, swipe, handwriting...) never sees UniOS's text fields. On Android the
launcher can open a small native field at the bottom of the screen that has the system
keyboard (MainActivity.systemInputOpen, launcher input/SystemInput.kt). This module
mirrors that field into the UniOS InputText that had focus, live, as you type:

  - every change of the native field is applied as "delete what changed, add the new end",
    so composing text, autocorrect and the IME's own backspace all land correctly;
  - a backspace in the empty native field deletes the character before it in UniOS;
  - Done (✓) or Back closes the native field.
  - UniOS's own keyboard always closes while the phone's is open (never two keyboards on screen).
  - UniOS ends above the phone's keyboard and its field while they are open, and gets its own
    keyboard back when it closes (setting kos_phone_keyboard_room, needs a launcher that reports
    the free area, apps/kos/androidbars.lua). Otherwise the phone's keyboard floats over the bottom
    of the screen and a tap on the field brings UniOS's keyboard back.
  - That new size makes windows build their text fields anew. The session waits for the new
    field (`leave`, `adopt`) instead of closing with the old one.

Two ways in:
  - the "⌨ Phone keyboard" strip on top of UniOS's keyboard, and the ⌨ in the globe key's
    popup (swipe down on 🌐), open it once;
  - Settings › Keyboard › "Use phone keyboard" opens it instead of UniOS's keyboard for
    every text field (setting keyboard_use_system_ime).

The pure parts (parse, plan, utf8chars) carry no device code, for tools/corridor/systeminput_test.lua.
]]

local SystemInput = {
    OPEN = 1,
    POLL_S = 0.1,
    MAX_STATE_BYTES = 1024 * 1024, -- a longer (or negative) length from Java is refused
    SETTING_ALWAYS = "keyboard_use_system_ime",
    SETTING_STRIP = "keyboard_system_ime_strip",
    SAFETY_S = 2, -- how often to ask when the launcher wakes KOReader for each change
    RESIZE_S = 1, -- how long after a resize a closed field may come back as a new one
    session = nil,
    resized_at = nil,
    bridge = nil, -- set by tests; otherwise the JNI bridge below
}

---------------------------------------------------------------- pure

--- Splits a UTF-8 string into characters (code points).
function SystemInput.utf8chars(s)
    local chars = {}
    for c in (s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        chars[#chars + 1] = c
    end
    return chars
end

--- Reads "seq\tstatus\tdels\ttext" from the launcher. Returns nil on junk.
function SystemInput.parse(state)
    if type(state) ~= "string" then return nil end
    local seq, status, dels, text = state:match("^(%d+)\t(%d+)\t(%d+)\t(.*)$")
    if not seq then return nil end
    return { seq = tonumber(seq), status = tonumber(status), dels = tonumber(dels), text = text }
end

--- How to turn what UniOS shows into the native field's new text.
-- prev_text/prev_dels: what was applied last time; text/dels: the new state.
-- Returns the number of characters to delete before the cursor, then the text to add.
function SystemInput.plan(prev_text, prev_dels, text, dels)
    local a, b = SystemInput.utf8chars(prev_text), SystemInput.utf8chars(text)
    local same = 0
    while same < #a and same < #b and a[same + 1] == b[same + 1] do
        same = same + 1
    end
    local ndel = (#a - same) + math.max(0, (dels or 0) - (prev_dels or 0))
    return ndel, table.concat(b, "", same + 1)
end

---------------------------------------------------------------- JNI bridge

local jni_bridge = {}

local function activity()
    local ok, android = pcall(require, "android")
    if ok and type(android) == "table" and android.app and android.jni and android.app.activity then
        return android
    end
end

local function methodId(env, android, name, sig)
    local cls = env[0].GetObjectClass(env, android.app.activity.clazz)
    local mid = env[0].GetMethodID(env, cls, name, sig)
    env[0].DeleteLocalRef(env, cls)
    if mid == nil then
        if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
        return nil
    end
    return mid
end

local has_bridge
function jni_bridge.available()
    if has_bridge ~= nil then return has_bridge end
    local android = activity()
    if not android then has_bridge = false return false end
    has_bridge = android.jni:context(android.app.activity.vm, function(jni)
        return methodId(jni.env, android, "systemInputState", "()Ljava/lang/String;") ~= nil
    end) and true or false
    return has_bridge
end

--- Does this launcher wake KOReader for each change? (An older one must be asked often.)
local has_wake
function jni_bridge.wakes()
    local android = has_wake == nil and activity()
    if android then
        has_wake = android.jni:context(android.app.activity.vm, function(jni)
            return methodId(jni.env, android, "systemInputWakes", "()Z") ~= nil
        end) and true or false
    end
    return has_wake
end

--- Opens the field; `word` (the word before the cursor) is put in it, so the phone's keyboard
-- sees it (suggestions, translation). Older launchers have no systemInputOpenWith: then the field
-- opens empty and open() returns false, so Lua does not expect the word there.
function jni_bridge.open(hint, word)
    local android = activity()
    if not android then return false end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env = jni.env
        local jhint = env[0].NewStringUTF(env, hint or "")
        local with = word and word ~= "" and methodId(env, android, "systemInputOpenWith", "(Ljava/lang/String;Ljava/lang/String;)V")
        if with then
            local jword = env[0].NewStringUTF(env, word)
            env[0].CallVoidMethod(env, android.app.activity.clazz, with, jhint, jword)
            env[0].DeleteLocalRef(env, jword)
            env[0].DeleteLocalRef(env, jhint)
            return true
        end
        local mid = methodId(env, android, "systemInputOpen", "(Ljava/lang/String;)V")
        if mid then env[0].CallVoidMethod(env, android.app.activity.clazz, mid, jhint) end
        env[0].DeleteLocalRef(env, jhint)
        return false
    end) == true
end

function jni_bridge.state()
    local android = activity()
    if not android then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env = jni.env
        local mid = methodId(env, android, "systemInputState", "()Ljava/lang/String;")
        if not mid then return nil end
        local jstr = env[0].CallObjectMethod(env, android.app.activity.clazz, mid)
        if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
        if jstr == nil then return nil end
        -- Not jni:to_string, which trusts the length as it is.
        local s
        local len = tonumber(env[0].GetStringUTFLength(env, jstr)) or -1
        if len >= 0 and len < SystemInput.MAX_STATE_BYTES then
            local utf = env[0].GetStringUTFChars(env, jstr, nil)
            if utf ~= nil then
                s = require("ffi").string(utf, len)
                env[0].ReleaseStringUTFChars(env, jstr, utf)
            end
        end
        env[0].DeleteLocalRef(env, jstr)
        return s
    end)
end

function jni_bridge.close()
    local android = activity()
    if not android then return end
    android.jni:context(android.app.activity.vm, function(jni)
        local env = jni.env
        local mid = methodId(env, android, "systemInputClose", "()V")
        if mid then env[0].CallVoidMethod(env, android.app.activity.clazz, mid) end
    end)
end

local function bridge()
    return SystemInput.bridge or jni_bridge
end

---------------------------------------------------------------- session

--- pure: the word right before the cursor. chars = list of characters, pos = where the next
-- character goes (InputText's charlist and charpos). Stops at white space; "" when there is none.
function SystemInput.wordBefore(chars, pos)
    local out = {}
    local i = (pos or (#chars + 1)) - 1
    while i >= 1 and chars[i] and not chars[i]:match("^%s$") do
        table.insert(out, 1, chars[i])
        i = i - 1
    end
    return table.concat(out)
end

--- True when this launcher can open the phone's keyboard.
function SystemInput.available()
    local b = bridge()
    local ok, yes = pcall(b.available)
    return ok and yes == true
end

function SystemInput.isAlways()
    return G_reader_settings ~= nil and G_reader_settings:isTrue(SystemInput.SETTING_ALWAYS)
end

function SystemInput.showStrip()
    return G_reader_settings == nil or G_reader_settings:nilOrTrue(SystemInput.SETTING_STRIP)
end

function SystemInput.isOpen()
    return SystemInput.session ~= nil
end

--- Does the launcher make UniOS smaller while the phone's keyboard is open?
function SystemInput.makesRoom()
    local ok, Bars = pcall(require, "apps/kos/androidbars")
    return ok and Bars.makesRoom ~= nil and Bars.makesRoom()
end

--- Seconds, for RESIZE_S. Replaced by tests.
function SystemInput.now() return os.time() end

--- The screen is about to get another size: windows may build their text fields anew.
function SystemInput.resized() SystemInput.resized_at = SystemInput.now() end

--- Runs `fn`, which gives the screen another size. However long that takes, a field that closes
-- meanwhile may come back: a slow device needs more than RESIZE_S to build everything anew, and
-- the phone's keyboard closed by itself then.
function SystemInput.whileResizing(fn)
    local before = SystemInput.resizing
    SystemInput.resizing = true
    local ok, res = pcall(fn)
    SystemInput.resizing = before
    SystemInput.resized()
    if not ok then error(res, 0) end
    return res
end

--- The InputText of the session is gone. Right after a resize the same field soon comes back.
function SystemInput.leave(input)
    local session = SystemInput.session
    if not session or session.input ~= input then return end
    local at = SystemInput.resized_at
    if not SystemInput.resizing and (not at or SystemInput.now() - at > SystemInput.RESIZE_S) then
        return SystemInput.finish(true)
    end
    session.input = nil
    session.waiting = { text = input.text, hint = input.hint }
    require("ui/uimanager"):scheduleIn(SystemInput.RESIZE_S, function()
        if SystemInput.session == session and not session.input then SystemInput.finish(true) end
    end)
end

--- A new InputText: does the session wait for it?
function SystemInput.adopt(input)
    local session = SystemInput.session
    local waiting = session and not session.input and session.waiting
    if not waiting or input.readonly or input.for_measurement_only or input.focused == false then return false end
    if input.text ~= waiting.text or input.hint ~= waiting.hint then return false end
    session.input, session.waiting = input, nil
    return true
end

--- Applies one launcher state to the session's InputText. Returns true while still open.
function SystemInput.step(session, state)
    local st = SystemInput.parse(state)
    if not st or not session.input then return true end -- between two fields: applied to the next one
    if st.seq ~= session.seq then
        local ndel, add = SystemInput.plan(session.text, session.dels, st.text, st.dels)
        local input = session.input
        for _ = 1, ndel do input:delChar() end
        if add ~= "" then input:addChars(add) end
        session.seq, session.text, session.dels = st.seq, st.text, st.dels
    end
    return st.status == SystemInput.OPEN
end

--- Opens the phone's keyboard for `input` (an InputText).
-- opts.hint: placeholder text; opts.keyboard: the VirtualKeyboard to hide meanwhile.
-- Returns false when the launcher has no bridge (then UniOS's keyboard stays).
function SystemInput.open(input, opts)
    opts = opts or {}
    if not input or not SystemInput.available() then return false end
    if SystemInput.session then SystemInput.finish() end
    local session = { input = input, seq = -1, text = "", dels = 0 }
    -- The first poll returns the fresh field: start from there, not from an old one.
    local first = SystemInput.parse(bridge().state() or "")
    -- The word before the cursor goes into the field (masih 2026-12-23: the keyboard must have the
    -- word, for its suggestions and translation). It is already in UniOS's field, so a change of it
    -- there replaces it here.
    local word = SystemInput.wordBefore(input.charlist or {}, input.charpos)
    if bridge().open(opts.hint or "", word) == true then session.text = word end
    -- UniOS's own keyboard closes meanwhile (masih 2026-12-23: two keyboards on screen, a dead
    -- one under the working one, took half the screen). Tapping the field brings it back; when the
    -- launcher made room for the phone's keyboard (androidbars), closing it brings it back by itself.
    local kb = opts.keyboard or input.keyboard
    if kb and kb.isVisible and kb:isVisible() and kb.hideKeyboard then
        if SystemInput.makesRoom() then
            session.own_keyboard = true
            SystemInput.session = session -- the field may be built anew while the keyboard closes
            SystemInput.whileResizing(function() kb:hideKeyboard() end)
        else
            kb:hideKeyboard()
        end
    end
    session.skip_seq = first and first.seq
    SystemInput.session = session
    SystemInput.schedule()
    return true
end

function SystemInput.poll()
    local session = SystemInput.session
    if not session then return end
    -- protected: an error here runs outside any pcall (a scheduled task) and would end the process
    local ok_state, state = pcall(bridge().state)
    if not ok_state then
        local ok_l, logger = pcall(require, "logger")
        if ok_l then logger.warn("SystemInput: state failed:", state) end
        SystemInput.failures = (SystemInput.failures or 0) + 1
        if SystemInput.failures >= 3 then SystemInput.finish() else SystemInput.schedule() end
        return
    end
    SystemInput.failures = 0
    local st = SystemInput.parse(state or "")
    -- Ignore the state from before our open() reached the UI thread.
    if st and session.skip_seq and st.seq <= session.skip_seq then
        SystemInput.schedule()
        return
    end
    session.skip_seq = nil
    local ok, still_open = pcall(SystemInput.step, session, state)
    if ok and still_open then
        SystemInput.schedule()
    else
        SystemInput.finish()
    end
end

--- The launcher woke KOReader: perhaps the text changed.
function SystemInput.wake()
    local session = SystemInput.session
    if not session then return end
    local UIManager = require("ui/uimanager")
    UIManager:unschedule(SystemInput.poll)
    UIManager:nextTick(SystemInput.poll)
end

function SystemInput.schedule()
    local ok, UIManager = pcall(require, "ui/uimanager")
    if ok and UIManager and UIManager.scheduleIn then
        local b = bridge()
        UIManager:scheduleIn(b.wakes and b.wakes() and SystemInput.SAFETY_S or SystemInput.POLL_S, SystemInput.poll)
    end
end

--- Closes the native field, and brings UniOS's keyboard back if it made way.
-- field_gone: the InputText itself is closing.
function SystemInput.finish(field_gone)
    local session = SystemInput.session
    if not session then return end
    SystemInput.session = nil
    local ok, UIManager = pcall(require, "ui/uimanager")
    if ok and UIManager and UIManager.unschedule then UIManager:unschedule(SystemInput.poll) end
    pcall(bridge().close)
    local input = session.input
    if session.own_keyboard and input and not field_gone then
        SystemInput.whileResizing(function() input.keyboard:showKeyboard() end)
        if input.parent and input.parent.keyboard_visible == false then input.parent.keyboard_visible = true end
    end
end

return SystemInput
