-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Key gate: KOReader keeps a hardware key only while it has a use for it.

Every other key goes back to Android unhandled, so Android does what it does for any app:
volume panel, media, assistant, keyboard shortcuts (Meta+…, Alt+Tab, DeX), Back to the
previous app. KOReader works with Android's own key and intent dispatch, not against it.

Where: the NDK call AInputQueue_preDispatchEvent is the point at which Android lets
something other than the app take an event. The gate wraps that one call: a key KOReader
does not keep is finished there with handled = 0 and never reaches KOReader's input queue.
No base (ffi/input_android.lua) code is copied or changed.

What KOReader keeps:
- Back: always. KOReader walks its own stack (dialogs, links, folders, reader → file browser)
  and, at its bottom, hands over to Android itself (Device:leaveToPreviousApp).
- Volume up/down: only while a document is open and "Volume keys" is on (page turns).
- Any key with Meta (Windows/Search key) held: never; those are system shortcuts.
- Every other key: only if KOReader's event map gives it a name; unnamed keys are useless to it.
A key's decision is taken at its first press and reused for its repeats and release, so
neither side ever sees half of a key stroke.

The decision part is pure (no ffi), so it is tested on a desktop Lua (tools/corridor/test.lua).
@module device.android.keygate
]]

local KeyGate = {
    -- Android NDK constants (android/input.h, android/keycodes.h)
    EVENT_TYPE_KEY = 1,
    ACTION_DOWN = 0,
    ACTION_UP = 1,
    META_META_ON = 0x10000,
    KEYCODE_BACK = 4,
    KEYCODE_VOLUME_UP = 24,
    KEYCODE_VOLUME_DOWN = 25,
}

local function has_meta(meta)
    return math.floor((meta or 0) / KeyGate.META_META_ON) % 2 == 1
end

--- Pure decision: does KOReader keep this key now?
-- @tparam int code Android key code
-- @tparam int meta Android meta state
-- @tparam table ctx {event_map = {[code] = name}, volume_keys_in_use = bool}
-- @treturn bool true = KOReader keeps it, false = Android gets it
function KeyGate.decide(code, meta, ctx)
    if code == KeyGate.KEYCODE_BACK then return true end
    if has_meta(meta) then return false end
    if code == KeyGate.KEYCODE_VOLUME_UP or code == KeyGate.KEYCODE_VOLUME_DOWN then
        return ctx.volume_keys_in_use and true or false
    end
    return ctx.event_map ~= nil and ctx.event_map[code] ~= nil
end

--- A gate with memory of the keys that are down.
-- @tparam function context returns the ctx table for KeyGate.decide (called once per key press)
function KeyGate.new(context)
    local gate = { held = {}, context = context }
    --- @treturn bool keep
    function gate:filter(code, action, meta, repeat_count)
        if action == KeyGate.ACTION_DOWN then
            if (repeat_count or 0) == 0 or self.held[code] == nil then
                self.held[code] = KeyGate.decide(code, meta, self.context())
            end
            return self.held[code]
        elseif action == KeyGate.ACTION_UP then
            local keep = self.held[code]
            self.held[code] = nil
            if keep == nil then keep = KeyGate.decide(code, meta, self.context()) end
            return keep
        end
        return KeyGate.decide(code, meta, self.context())
    end
    return gate
end

--- Wraps android.lib so that keys the gate does not keep go back to Android.
-- Must run before ffi/input_android reads events (Device:init does it first).
function KeyGate.install(android, context)
    if android._keygate then return android._keygate end
    local lib = android.lib
    local gate = KeyGate.new(context)
    local proxy = setmetatable({}, { __index = function(t, k)
        local v = lib[k]
        rawset(t, k, v)
        return v
    end })
    proxy.AInputQueue_preDispatchEvent = function(queue, event)
        local taken = lib.AInputQueue_preDispatchEvent(queue, event)
        if taken ~= 0 then return taken end -- the IME has it
        if lib.AInputEvent_getType(event) ~= KeyGate.EVENT_TYPE_KEY then return 0 end
        local ok, keep = pcall(gate.filter, gate,
            lib.AKeyEvent_getKeyCode(event), lib.AKeyEvent_getAction(event),
            lib.AKeyEvent_getMetaState(event), lib.AKeyEvent_getRepeatCount(event))
        if not ok or keep then return 0 end -- on any error KOReader keeps the key, as before
        lib.AInputQueue_finishEvent(queue, event, 0) -- not handled: Android's turn
        return 1
    end
    android.lib = proxy
    android._keygate = gate
    return gate
end

return KeyGate
