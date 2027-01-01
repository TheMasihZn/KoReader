-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Voice wave: the microphone stays open, and while you talk a Gemini Live style animation (four
pills in Google's colours over a glow rising from the bottom edge) moves with your voice.

Where it draws: a strip of its own along the bottom of the screen (Dock.setReserve), so nothing
is drawn on top of anything (ARCHITECTURE.md principle 6). Everything else lays out above it, and
the keyboard docks above it. Silent, the strip shows four dim dots.

The microphone: the launcher's VoiceService (a foreground service of type microphone, with its
notification) measures loudness only; nothing is recorded or sent. This plugin polls
MainActivity.voiceLevel()/voiceBands() over JNI.

Settings: voicewave_enabled (default on), voicewave_height (dp, default 56).
]]

local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "plugins/voicewave.koplugin"
local Wave = dofile(plugin_dir .. "/wave.lua")
local ok_sp, StartPage = pcall(require, "apps/kos/startpage")
if not ok_sp then StartPage = nil end
local ok_if, InfiniFrame = pcall(require, "apps/kos/infiniframe")
if not ok_if then InfiniFrame = nil end
local ok_vl, VoiceLyrics = pcall(require, "apps/kos/voicelyrics")
if not ok_vl then VoiceLyrics = nil end
local ok_cap, Captions = pcall(require, "apps/kos/captions")
if not ok_cap then Captions = nil end
local ok_fs, FourierSeed = pcall(require, "apps/kos/fourierseed")
if not ok_fs then FourierSeed = nil end

local Screen = Device.screen

---------------------------------------------------------------- microphone (JNI)

local ok_android, android = pcall(require, "android")

local function hasJni()
    return ok_android and type(android) == "table" and android.app and android.jni and android.app.activity
end

--- Calls an int method of MainActivity; nil if this launcher has no such method (stock APK).
local function callInt(method)
    if not hasJni() then return nil end
    return android.jni:context(android.app.activity.vm, function(jni)
        local env = jni.env
        local cls = env[0].GetObjectClass(env, android.app.activity.clazz)
        local mid = env[0].GetMethodID(env, cls, method, "()I")
        env[0].DeleteLocalRef(env, cls)
        if mid == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return nil
        end
        return tonumber(env[0].CallIntMethod(env, android.app.activity.clazz, mid))
    end)
end

local function callVoid(method)
    if not hasJni() then return end
    android.jni:context(android.app.activity.vm, function(jni)
        local env = jni.env
        local cls = env[0].GetObjectClass(env, android.app.activity.clazz)
        local mid = env[0].GetMethodID(env, cls, method, "()V")
        env[0].DeleteLocalRef(env, cls)
        if mid == nil then
            if env[0].ExceptionCheck(env) ~= 0 then env[0].ExceptionClear(env) end
            return
        end
        env[0].CallVoidMethod(env, android.app.activity.clazz, mid)
    end)
end

---------------------------------------------------------------- colours and painting

local Blitbuffer = require("ffi/blitbuffer")

-- Google's four (the Gemini Live dots), and the glow's blue -> violet -> pink
local PILL_COLORS = {
    { 0x42, 0x85, 0xF4 }, -- blue
    { 0xEA, 0x43, 0x35 }, -- red
    { 0xFB, 0xBC, 0x05 }, -- yellow
    { 0x34, 0xA8, 0x53 }, -- green
}
local GLOW_STOPS = { { 0x42, 0x85, 0xF4 }, { 0x9B, 0x72, 0xCB }, { 0xD9, 0x65, 0x70 }, { 0x42, 0x85, 0xF4 } }

local function rgb(c, k)
    k = k or 1
    local color = Blitbuffer.ColorRGB32(math.floor(c[1] * k), math.floor(c[2] * k), math.floor(c[3] * k), 0xFF)
    -- night mode inverts the whole screen when it is shown: pre-invert so the colours come out true
    if Screen.night_mode then color = color:invert() end
    return color
end

local function glowRGB(u)
    local n = #GLOW_STOPS - 1
    local f = math.min(n - 1e-6, math.max(0, u * n))
    local i = math.floor(f)
    local t = f - i
    local a, b = GLOW_STOPS[i + 1], GLOW_STOPS[i + 2]
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function glowColor(u, k) return rgb(glowRGB(u), k) end

--- The taskbar's background is light or dark grey: colours fade into it. The strip of its own is nearly black.
local function isBar(bg) return bg[1] + bg[2] + bg[3] > 80 end

--- The glow's colour at `u`, `k` strong, laid over the background.
local function glowOn(bg, u, k)
    if not isBar(bg) then return glowColor(u, k) end
    local c = glowRGB(u)
    return rgb({ bg[1] + (c[1] - bg[1]) * k, bg[2] + (c[2] - bg[2]) * k, bg[3] + (c[3] - bg[3]) * k })
end

--- The voice: glow, ribbon and the four pills, inside `rect` of `bb`, on a background that is already painted.
-- `free`: it lies on the page itself, without a bar around it: then there is no glow, only the marks.
local function paintVoice(bb, rect, bg, rt, free)
    local st = rt.wave
    local x0, y0, w, h = rect.x, rect.y, rect.w, rect.h
    local bar = isBar(bg)
    -- Lean glow: 4px vertical bands x 8 segments (~7x fewer FFI calls, zero lag)
    local glow = Wave.glow(st)
    if glow > 0.02 and not free then
        local glow_h = math.floor(h * (0.35 + 0.65 * glow))
        local segments = bar and 20 or 8
        local seg_w = math.ceil(w / segments)
        local drift = (rt.t * 0.15) % 1
        for r = 0, glow_h - 1, 4 do
            local k = glow * (1 - r / glow_h) ^ 2 * 0.85
            if k > 0.02 then
                local bh = math.min(4, glow_h - r)
                for s = 0, segments - 1 do
                    local u = ((s + 0.5) / segments + drift) % 1
                    -- inside the taskbar the glow fades out to both sides, so it has no edges
                    local side = bar and math.sin((s + 0.5) / segments * math.pi) or 1
                    bb:paintRectRGB32(x0 + s * seg_w, y0 + h - r - bh, math.max(0, math.min(seg_w, w - s * seg_w)), bh, glowOn(bg, u, k * side))
                end
            end
        end
    end

    -- Fourier-seeded artistic Lissajous ribbon (14 minimal-pixel nodes; signal processing as artistic seed!)
    if FourierSeed and rt.fseed and rt.fseed.bloom6 and rt.fseed.bloom6 > 0.03 then
        local ribbon_w = math.min(math.floor(w * 0.42), math.max(96, h * 3))
        local ribbon_x = x0 + math.floor((w - ribbon_w) / 2)
        local pts = FourierSeed.artisticRibbon(rt.fseed, ribbon_w, h, 14)
        for idx, pt in ipairs(pts) do
            local u = ((idx - 1) / #pts + (rt.fseed.centroid or 0.3)) % 1
            bb:paintRectRGB32(ribbon_x + pt.x, y0 + pt.y, 2, 2, glowOn(bg, u, pt.intensity * 0.85))
        end
    end

    -- The four pills: critically damped spring heights + single solid body blit + sub-pixel edge caps
    -- (narrower where the strip is only a part of the taskbar)
    local pill_w = math.max(3, math.min(math.floor(h * 0.2), math.floor(w * 0.1)))
    local gap = math.max(2, math.floor(pill_w * 0.7))
    local heights = rt.spring_h or (st.active and Wave.bars(st, rt.t) or { 0, 0, 0, 0 })
    local bright = st.active and 1 or 0.45
    local max_h = math.max(pill_w, h - 2 * math.floor(h * 0.18))
    local total_w = 4 * pill_w + 3 * gap
    local px0 = x0 + math.floor((w - total_w) / 2)
    local half_r = math.floor(pill_w / 2)
    for i = 1, 4 do
        local frac_h = pill_w + (max_h - pill_w) * math.max(0, math.min(1, heights[i] or 0))
        local y_start = y0 + (h - frac_h) * 0.5
        local y_end = y_start + frac_h
        local px = px0 + (i - 1) * (pill_w + gap)
        local base_c = PILL_COLORS[i]
        local scaled_c = {}
        for k = 1, 3 do
            local from = not rt.on and 128 or base_c[k] -- grey while the microphone is off
            scaled_c[k] = math.floor((bar and bg[k] or 0) * (1 - bright) + from * bright + 0.5)
        end
        local color = rgb(scaled_c, 1)
        local ph = math.max(pill_w, math.floor(frac_h + 0.5))
        local py = math.floor(y_start + 0.5)
        local cap = math.min(half_r, math.floor(ph / 2))
        -- Sub-pixel optical top/bottom edge rows (<0.1 px perceived smoothness at low FPS!)
        if InfiniFrame then
            local top_row, top_a, _sy, _sh, bot_row, bot_a = InfiniFrame.subpixelSpan(y_start, y_end)
            local tip_inset = math.min(cap, math.max(1, math.floor(pill_w * 0.25)))
            local tip_w = pill_w - 2 * tip_inset
            if top_row and tip_w > 0 and top_a > 0.05 then
                bb:paintRectRGB32(px + tip_inset, top_row, tip_w, 1, rgb(InfiniFrame.blendRgb(scaled_c, bg, top_a), 1))
            end
            if bot_row and tip_w > 0 and bot_a > 0.05 then
                bb:paintRectRGB32(px + tip_inset, bot_row, tip_w, 1, rgb(InfiniFrame.blendRgb(scaled_c, bg, bot_a), 1))
            end
        end
        -- Top rounded cap
        for row = 0, cap - 1 do
            local inset = Wave.pillInset(row, pill_w, ph)
            if pill_w - 2 * inset > 0 then
                bb:paintRectRGB32(px + inset, py + row, pill_w - 2 * inset, 1, color)
            end
        end
        -- Single solid interior body blit (1 FFI call instead of ph calls!)
        local body_h = ph - 2 * cap
        if body_h > 0 then
            bb:paintRectRGB32(px, py + cap, pill_w, body_h, color)
        end
        -- Bottom rounded cap
        for row = ph - cap, ph - 1 do
            local inset = Wave.pillInset(row, pill_w, ph)
            if pill_w - 2 * inset > 0 then
                bb:paintRectRGB32(px + inset, py + row, pill_w - 2 * inset, 1, color)
            end
        end
    end
end

local openListen -- forward: the lyrics window (apps/kos/listenwindow.lua)

--- A tap on the dots: write down what is said next, or run it as a voice command.
local function dictate()
    if openListen and openListen() then return end
    if not VoiceLyrics then return end
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if ok_sv and not Services.enabled("mic") then
        UIManager:show(InfoMessage:new{ text = _("Microphone is switched off in Quick settings."), timeout = 2 })
        return
    end
    UIManager:nextTick(function()
        local q_root = require("apps/kos/qfractal").here()
        -- the speech model inside the APK; an APK without it falls back to Termux
        local dictating = Device:isAndroid() and callInt("voiceDictate")
        if dictating == 2 then return end -- Android is asking for the microphone: tap again afterwards
        if dictating == 3 then -- the microphone is let go while another app records (function micYield)
            UIManager:show(InfoMessage:new{ text = _("Another app has the microphone."), timeout = 2 })
            return
        end
        VoiceLyrics.state.listening = true
        if Device:isAndroid() and dictating ~= 1 then
            VoiceLyrics.triggerAndroidDictation(q_root)
        end
        VoiceLyrics.pollFeed(q_root)
        UIManager:show(InfoMessage:new{
            text = _("Listening (Spotify lyrics mode)…\nSpeak freely; say \"type …\" to type or \"paste\" to paste."),
            timeout = 2,
        })
    end)
end

local Runtime -- forward

--- The strip: paints itself into the reserved rows of the full screen buffer, never into the
-- content viewport. Taps on the left Home-return arrow go straight back to the start page;
-- every other event passes down to the windows under it in the stack.
-- With the Windows look the strip is the taskbar (apps/kos/wintaskbar.lua), which draws the voice at its left end;
-- while someone speaks only that part is painted again.
local Strip = Widget:extend{
    name = "voicewave_strip",
    -- a toast: kept on top of every window; onGesture intercepts ONLY the left Home-return arrow
    toast = true,
    rect = nil,    -- full-screen rectangle of the reserved strip
    runtime = nil,
}

function Strip:getSize()
    return Geom:new{ w = 0, h = 0 }
end

function Strip:currentRect()
    local ok_d, Dock = pcall(require, "ui/dock")
    if ok_d and Dock and Dock.reserveRect then
        local r = Dock.reserveRect()
        if r and r.h and r.h > 0 and r.w and r.w > 0 then
            self.rect = r
            return r
        end
    end
    return self.rect
end

--- Paint everything again (a movement of the voice alone sets `voice_only`, see tick).
function Strip:refresh()
    self.voice_only = nil
    UIManager:setDirty(self, "ui")
end

--- The taskbar for this strip, or nil without the Windows look.
function Strip:taskbar(rect)
    if not self.hosts_bar then return nil end
    if not self.bar or self.bar.width ~= rect.w then
        self.bar = require("apps/kos/wintaskbar"):new{ width = rect.w, host = self }
    end
    return self.bar
end

--- Everything on the taskbar can be tapped and held, except that a hold in a corner of the screen asks ALM.
function Strip:onBarGesture(ges, rect)
    if ges.ges ~= "tap" and ges.ges ~= "hold" then return false end
    if ges.pos.y < rect.y or ges.pos.y >= rect.y + rect.h then return false end
    if ges.ges == "hold" then
        local ok, AlmCorner = pcall(require, "apps/kos/almcorner")
        if ok and AlmCorner.enabled() then
            local zones = {}
            for i, key in ipairs(AlmCorner.ZONES) do zones[i] = G_defaults:readSetting(key) end
            if AlmCorner.inCorner(ges.pos, Screen:getWidth(), Screen:getHeight(), zones) then return false end
        end
    end
    self.bar:_touch(ges, ges.ges)
    if Runtime.strip == self then self:refresh() end
    return true
end

function Strip:onScreenResize()
    self:currentRect()
    self.voice_only = nil
    UIManager:setDirty(self, "ui")
    return false
end

function Strip:onSetDimensions()
    return self:onScreenResize()
end

function Strip:onGesture(ges)
    if type(ges) ~= "table" or (ges.ges ~= "tap" and not self.hosts_bar) or not ges.pos then return false end
    local rect = self:currentRect()
    if not rect then return false end
    if self:taskbar(rect) then return self:onBarGesture(ges, rect) end
    -- Left slot: Home-return arrow (↩)
    if StartPage and StartPage.arrowEnabled() and StartPage.hitTest(rect, ges.pos.x, ges.pos.y) then
        if not self._home_pending then
            self._home_pending = true
            UIManager:nextTick(function()
                self._home_pending = nil
                local ok, err = xpcall(StartPage.go, debug.traceback)
                if not ok then
                    logger.err("StartPage.go failed:", err)
                end
            end)
        end
        return true
    end
    -- Center slot (four voice pills): tap to trigger Spotify-lyrics dictation & voice commands
    if VoiceLyrics and ges.pos.y >= rect.y and ges.pos.y < (rect.y + rect.h) then
        local cx = rect.x + rect.w * 0.5
        local half_hit = math.max(rect.h, rect.w * 0.22)
        if math.abs(ges.pos.x - cx) <= half_hit then
            dictate()
            return true
        end
    end
    return false
end

--- How light the row right above the strip is: 255, or less behind a question.
function Strip.shadeAbove(bb, y0)
    if bb:getType() ~= Blitbuffer.TYPE_BBRGB32 then return 255 end
    local alpha = bb:getPixel(0, y0 - 1).alpha
    return alpha and alpha >= 144 and alpha or 255
end

function Strip:paintTo(_bb, _x, _y, _hint, painted_below)
    local rect = self:currentRect()
    local bb = Screen.full_bb
    if not (rect and rect.h > 0 and bb) then return end
    local bar = self:taskbar(rect)
    if bar then
        local slot, voice_only = bar.voice_rect, self.voice_only and not painted_below
        self.voice_only = nil
        if voice_only and slot then
            bar:paintVoice(bb)
        else
            bar:paintTo(bb, rect.x, rect.y)
        end
        return
    end
    local rt = self.runtime
    local x0, y0, w, h = rect.x, rect.y, rect.w, rect.h
    -- No strip to be seen (masih, 2026-12-26): these rows are paper like the page above, on which the kernel puts the
    -- gradient, and in the shade when the page is (behind a question). Only the marks themselves are drawn.
    bb:paintRect(x0, y0, w, h, Blitbuffer.COLOR_WHITE)
    local page = Screen.night_mode and { 0, 0, 0 } or { 0xFF, 0xFF, 0xFF }
    if rt.on then
        paintVoice(bb, rect, page, rt, true)
    end

    -- Always-visible Home-return arrow (↩) in the dedicated left slot (zero overlap with pills)
    if StartPage and StartPage.arrowEnabled() then
        local btn = StartPage.buttonRect(rect)
        if btn then
            local icon_size = math.max(18, math.min(math.floor(btn.h * 0.44), math.floor(btn.w * 0.48)))
            local ix = btn.x + math.floor((btn.w - icon_size) / 2)
            local iy = btn.y + math.floor((btn.h - icon_size) / 2)
            for _i, r in ipairs(StartPage.arrowRects(icon_size)) do
                bb:paintRect(ix + r[1], iy + r[2], r[3], r[4], Blitbuffer.COLOR_BLACK)
            end
        end
    end
    -- the page above says how dark it is (ui/sky.lua keeps that in the fourth byte of a pixel)
    local ok_sky, Sky = pcall(require, "apps/kos/ui/sky")
    if ok_sky and Sky.active() and y0 > 0 then
        local light = Strip.shadeAbove(bb, y0)
        if light < 255 then Sky.shade(bb, x0, y0, w, h, 1 - light / 255) end
    end
end

---------------------------------------------------------------- runtime (one for the whole app)

-- The file manager and the reader each create the plugin; the microphone, the strip and the
-- timer belong to the app, so they live here, once.
Runtime = {
    on = false, wave = Wave.new(), t = 0, strip = nil, painted_idle = false,
    spring_h = { 0, 0, 0, 0 }, spring_v = { 0, 0, 0, 0 }, last_dt = 1 / 20,
}

function Runtime.enabled()
    return G_reader_settings:nilOrTrue("voicewave_enabled")
end

local function relayout()
    UIManager:broadcastEvent(Event:new("ScreenResize", Screen:getSize()))
end

local function stripHeight()
    return Screen:scaleBySize(G_reader_settings:readSetting("voicewave_height") or 56)
end

--- With the Windows look the taskbar takes the strip's place, so there is one bar.
local function wantsTaskbar()
    local ok, Taskbar = pcall(require, "apps/kos/wintaskbar")
    return ok and Taskbar.enabled() and G_reader_settings:nilOrTrue("kos_navbar") and Taskbar
end

--- Tells the windows whether to draw a taskbar of their own. Returns true if that changed.
local function setHosted(on)
    local ok, Taskbar = pcall(require, "apps/kos/wintaskbar")
    if not ok or (Taskbar.hosted or false) == on then return false end
    Taskbar.hosted = on
    return true
end

--- Rows the bar needs at the scale in use.
local function wantedHeight()
    local Taskbar = wantsTaskbar()
    return Taskbar and Taskbar.height() or stripHeight()
end

function Runtime.showStrip()
    local Dock = require("ui/dock")
    local Taskbar = wantsTaskbar()
    local before = Dock.reserved_bottom or 0
    local changed = setHosted(Taskbar and true or false) -- first: setReserve lays the windows out again
    local rect = Dock.setReserve(wantedHeight())
    if not rect then
        if setHosted(false) ~= changed then relayout() end
        logger.warn("VoiceWave: no strip here (e-ink, rotated or dock off): not shown")
        return false
    end
    if not Runtime.strip then
        Runtime.strip = Strip:new{ runtime = Runtime }
        -- show() sets the tap options of the window below from the shown widget: keep them
        local Input = Device.input
        local keep = { Input.disable_double_tap, Input.allow_concurrent_taps, Input.tap_interval_override }
        UIManager:show(Runtime.strip)
        Input.disable_double_tap, Input.allow_concurrent_taps, Input.tap_interval_override = keep[1], keep[2], keep[3]
    end
    Runtime.strip.rect = rect
    Runtime.strip.hosts_bar = Taskbar and true or false
    Runtime.strip.owns_touch = Runtime.strip.hosts_bar
    Runtime.strip.bar = nil
    if changed and before == rect.h then relayout() end
    Runtime.strip:refresh()
    Runtime.strip.dimen = Geom:new{ x = 0, y = 0, w = 1, h = 1 }
    return true
end

function Runtime.hideStrip()
    if Runtime.strip then
        UIManager:close(Runtime.strip)
        Runtime.strip = nil
    end
    local changed = setHosted(false)
    local Dock = require("ui/dock")
    if (Dock.reserved_bottom or 0) > 0 then Dock.setReserve(0) elseif changed then relayout() end
end

local tick -- forward

local function needsStrip()
    return Runtime.on or (StartPage and StartPage.arrowEnabled()) or wantsTaskbar() and true or false
end

--- Puts the right bar at the bottom: the taskbar, the strip of its own, or none.
function Runtime.updateStrip()
    if needsStrip() then return Runtime.showStrip() end
    Runtime.hideStrip()
end

function Runtime.start()
    if Runtime.on then return end
    local state = callInt("voiceStart")
    if state == nil then
        if needsStrip() then Runtime.showStrip() end
        UIManager:show(InfoMessage:new{ text = _("Voice wave needs the KOReader one-package APK (its launcher opens the microphone).") })
        return
    end
    if state == -1 then
        if needsStrip() then Runtime.showStrip() end
        UIManager:show(InfoMessage:new{ text = _("Microphone permission was refused. Allow it in Android Settings > Apps > Q > Permissions.") })
        return
    end
    Runtime.on = true
    if state == 2 then Runtime.listen() else Runtime.waitForMicrophone(60) end
    Runtime.wave = Wave.new()
    Runtime.showStrip()
    logger.info("VoiceWave: on (start state", state, ")")
    UIManager:unschedule(tick)
    UIManager:scheduleIn(0.2, tick)
end

--- The microphone is open: speech to text, and the sound around speech when it is on.
function Runtime.listen()
    -- speech to text rides on the open microphone unless switched off ("Write everything I say")
    if G_reader_settings:nilOrTrue("voice_stt_stream") then
        local r = callInt("speechStreamStart")
        if r == 0 then logger.warn("VoiceWave: this APK has no speech model (Whisper); nothing is written down") end
    end
    -- keeping the sound around speech is off unless switched on ("Keep the sound around speech")
    if G_reader_settings:isTrue("voice_record") then callInt("recordingStart") end
end

--- The first start asks for the microphone (state 1). Speech to text used to start only when it was already allowed,
-- so after "Allow" nothing was written until UniOS started again (found 2026-12-27). Ask once a second until it is on.
function Runtime.waitForMicrophone(tries)
    if not Runtime.on or tries <= 0 then return end
    UIManager:scheduleIn(1, function()
        if not Runtime.on then return end
        local state = callInt("voiceStart")
        if state == 2 then Runtime.listen()
        elseif state == 1 then Runtime.waitForMicrophone(tries - 1) end
    end)
end

function Runtime.stop()
    if not Runtime.on then
        if not needsStrip() then Runtime.hideStrip() end
        return
    end
    Runtime.on = false
    UIManager:unschedule(tick)
    callVoid("speechStreamStop")
    callVoid("recordingStop")
    -- the IPA layer keeps the microphone open when it is on
    if not G_reader_settings:isTrue("voice_ipa_stream") then callVoid("voiceStop") end
    if needsStrip() then
        if Runtime.strip then UIManager:setDirty(Runtime.strip, "ui") end
    else
        Runtime.hideStrip()
    end
    logger.info("VoiceWave: off")
end

--- masih 2026-12-31: a tap on the microphone opens a small window that writes what is said like Spotify's lyrics.
-- Listening stays as it was; if it was off, it is on while the window is open. Returns true when the window is up.
openListen = function()
    local ok, ListenWindow = pcall(require, "apps/kos/listenwindow")
    if not ok or not ListenWindow.enabled() or not VoiceLyrics then return false end
    if ListenWindow.isOpen() then ListenWindow.close() return true end -- a second tap closes it
    local ok_sv, Services = pcall(require, "apps/kos/services")
    if ok_sv and not Services.enabled("mic") then return false end -- dictate() says the microphone is switched off
    local started = false
    if not Runtime.on then
        Runtime.held = true
        Runtime.start()
        started = Runtime.on
    end
    if Runtime.on then callInt("speechStreamStart") end -- writing what is said (no-op when it already runs)
    local q_root = require("apps/kos/qfractal").here()
    VoiceLyrics.q_root = q_root
    pcall(VoiceLyrics.pollFeed, q_root)
    if VoiceLyrics.pollPartial then pcall(VoiceLyrics.pollPartial, q_root) end
    ListenWindow.open{
        state = VoiceLyrics.state,
        yielded = function() return callInt("voiceYielded") == 1 end,
        on_close = function()
            Runtime.held = nil
            if started and not Runtime.enabled() then Runtime.stop() end
        end,
    }
    return true
end

local FRAME_IDLE_WATCH = 1 / 4  -- quiet mic poll only (0 Hz screen redraws when settled!)

tick = function()
    if not Runtime.on then
        if Runtime.enabled() then Runtime.start() end
        return
    end
    if not Runtime.enabled() and not Runtime.held then Runtime.stop(); return end -- held: the lyrics window is open
    local dt = Runtime.last_dt or FRAME_IDLE_WATCH
    Runtime.t = Runtime.t + dt
    local level = callInt("voiceLevel")
    local db = (level and level > -1000) and level / 10 or nil
    local bands
    if db then
        local packed = callInt("voiceBands") or 0
        local b0 = packed % 1024
        local b1 = math.floor(packed / 1024) % 1024
        local b2 = math.floor(packed / 1048576) % 1024
        local total = math.max(1, b0 + b1 + b2)
        bands = { 3 * b0 / total / 2, 3 * b1 / total / 2, 3 * b2 / total / 2 }
    end
    local st = Wave.step(Runtime.wave, db, bands, dt)
    if FourierSeed then
        Runtime.fseed = FourierSeed.fromBands(st.amp, bands, Runtime.fseed, dt)
    end
    local targets = st.active and Wave.bars(st, Runtime.t) or { 0, 0, 0, 0 }

    -- Advance critically damped springs & compute peak pixel velocity for fewest-frame pacing
    local peak_vel_px = 0
    local strip = Runtime.strip
    local strip_h = (strip and strip.rect and strip.rect.h) or 120
    local max_span = math.max(20, strip_h * 0.65)
    local all_settled = true
    for i = 1, 4 do
        if InfiniFrame then
            local nh, nv, settled = InfiniFrame.stepSpring(Runtime.spring_h[i] or 0, Runtime.spring_v[i] or 0, targets[i], dt, 22)
            Runtime.spring_h[i], Runtime.spring_v[i] = nh, nv
            if not settled then all_settled = false end
            local v_px = math.abs(nv) * max_span
            if v_px > peak_vel_px then peak_vel_px = v_px end
        else
            Runtime.spring_h[i] = targets[i]
            if targets[i] > 0.01 then all_settled = false; peak_vel_px = 60 end
        end
    end

    local next_dt = FRAME_IDLE_WATCH
    if strip then
        if st.active or st.amp > 0.01 or not all_settled then
            Runtime.painted_idle = false
            if not UIManager._dirty[strip] then strip.voice_only = true end
            UIManager:setDirty(strip, "fast")
            if InfiniFrame then
                -- Velocity-adaptive pacing: bursts to 60 Hz on fast surges, drops to 12-15 Hz on slow drift!
                next_dt = InfiniFrame.nextInterval(math.max(peak_vel_px, st.active and 28 or 0), {
                    step_px = 1.75, min_dt = 1 / 60, max_dt = 1 / 12,
                }) or (1 / 15)
            else
                next_dt = 1 / 24
            end
        elseif not Runtime.painted_idle then
            Runtime.painted_idle = true
            UIManager:setDirty(strip, "ui")
            next_dt = FRAME_IDLE_WATCH
        end
    end
    Runtime.last_dt = next_dt
    -- Lightweight Q/voice/transcript.jsonl poll (~every 0.8s) for live Spotify-lyrics & voice commands
    -- and Q/voice/partial.txt (~every 0.25s): the words being spoken right now
    if VoiceLyrics then
        local q_root = require("apps/kos/qfractal").here()
        VoiceLyrics.q_root = q_root
        Runtime.vl_poll = (Runtime.vl_poll or 0) + dt
        Runtime.vl_partial = (Runtime.vl_partial or 0) + dt
        if Runtime.vl_partial >= 0.25 then
            Runtime.vl_partial = 0
            if VoiceLyrics.pollPartial then pcall(VoiceLyrics.pollPartial, q_root) end
        end
        local lw = package.loaded["apps/kos/listenwindow"]
        if Runtime.vl_poll >= (lw and lw.isOpen() and 0.25 or 0.8) then -- open: "up" is carried out sooner
            Runtime.vl_poll = 0
            pcall(VoiceLyrics.pollFeed, q_root)
            local ok_vc, VoiceCompose = pcall(require, "apps/kos/voicecompose")
            if ok_vc then pcall(VoiceCompose.tick, q_root) end
        end
        -- what was said, on every page (apps/kos/captions.lua); it only works when something changed
        if Captions then pcall(Captions.update, VoiceLyrics.state) end
    end
    UIManager:scheduleIn(next_dt, tick)
end

---------------------------------------------------------------- the plugin

local VoiceWave = WidgetContainer:extend{
    name = "voicewave",
    is_doc_only = false,
}

---------------------------------------------------------------- always-on IPA layer

--- Every sound the microphone hears, written as IPA in Q/voice/ipa/<device>.stream (launcher's IpaStream).
local Ipa = { tries = 0 }
local ok_ipa, IpaReader = pcall(require, "apps/kos/ipastream")

--- Reads the IPA stream twice a second while it is on: IPA triggers (Q/triggers.json, modality "ipa").
function Ipa.poll()
    if not G_reader_settings:isTrue("voice_ipa_stream") then Ipa.polling = false; return end
    if ok_ipa then
        local q_root = require("apps/kos/qfractal").here()
        pcall(IpaReader.poll, q_root)
        local lw = package.loaded["apps/kos/listenwindow"]
        if lw and lw.isOpen() then pcall(lw.refresh) end -- the IPA row of the lyrics window
    end
    UIManager:scheduleIn(0.5, Ipa.poll)
end

function Ipa.start()
    local state = callInt("ipaStreamStart")
    if state == nil then
        UIManager:show(InfoMessage:new{ text = _("This APK has no IPA layer yet."), timeout = 3 })
    elseif state == -1 then
        UIManager:show(InfoMessage:new{ text = _("Microphone permission was refused. Allow it in Android Settings > Apps > Permissions."), timeout = 4 })
    elseif state == 1 and Ipa.tries < 20 then
        -- Android is asking for the microphone: try again once it is answered
        Ipa.tries = Ipa.tries + 1
        UIManager:scheduleIn(3, function()
            if G_reader_settings:isTrue("voice_ipa_stream") then Ipa.start() end
        end)
    else
        Ipa.tries = 0
        if state == 2 and not Ipa.polling then Ipa.polling = true; UIManager:scheduleIn(0.5, Ipa.poll) end
        if state == 2 then pcall(function() require("apps/kos/pointing").start() end) end -- sentences known by their sound
    end
end

function Ipa.stop()
    callVoid("ipaStreamStop")
    if not Runtime.on then callVoid("voiceStop") end
end

function VoiceWave:init()
    self.ui.menu:registerToMainMenu(self)
    if Device:isAndroid() then
        -- after the first screen is up: the dock needs a laid-out UI
        UIManager:nextTick(function() UIManager:scheduleIn(1, function()
            if G_reader_settings:isTrue("voice_ipa_stream") then Ipa.start() end
            if Runtime.enabled() and not Runtime.on then
                Runtime.start()
            elseif not Runtime.strip then
                Runtime.updateStrip()
            end
        end) end)
    end
end

--- UniOS is closed: nothing listens any more. Otherwise Android starts the service again by itself.
function VoiceWave:onExit() callVoid("voiceStop") end

--- All sizes change at once (ui/dock.lua, Dock.once): the strip first.
function VoiceWave.newSizes()
    if Runtime.strip and require("ui/dock").reserved_bottom ~= wantedHeight() then Runtime.updateStrip() end
end
require("ui/dock").strip = VoiceWave.newSizes

--- The Windows look or the navigation bar was switched, or the screen changed.
function VoiceWave:onScreenResize()
    if not Runtime.strip or Runtime.update_pending then return end
    Runtime.update_pending = true
    UIManager:nextTick(function()
        Runtime.update_pending = nil
        local hosts = wantsTaskbar() and true or false
        if not Runtime.strip then return end
        -- a smaller window has a smaller scale (apps/kos/scaling.lua), and with it a lower bar
        if Runtime.strip.hosts_bar ~= hosts or require("ui/dock").reserved_bottom ~= wantedHeight() then
            Runtime.updateStrip()
        end
    end)
end
VoiceWave.onFitWindow = VoiceWave.onScreenResize -- a long press on the desktop
VoiceWave.onCoveredRowsChanged = VoiceWave.onScreenResize -- Android's taskbar can slide up, or can't any more

function VoiceWave:toggle()
    local on = not Runtime.enabled()
    G_reader_settings:saveSetting("voicewave_enabled", on)
    if on then Runtime.start() else Runtime.stop() end
end

function VoiceWave:onToggleVoiceWave()
    self:toggle()
    return true
end

function VoiceWave:launchApp()
    self:toggle()
end

function VoiceWave:addToMainMenu(menu_items)
    menu_items.voicewave = {
        text = _("Voice wave"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Listen and show the voice wave"),
                help_text = _("The microphone stays open (Android shows its notification and the green dot). What you say is turned into text on this phone (no audio is kept or sent) and written on the screen, and saved in Q/srt. While you talk, the strip along the bottom moves with your voice."),
                checked_func = function() return Runtime.enabled() and Runtime.on end,
                callback = function() self:toggle() end,
            },
            {
                text = _("Write what I say"),
                help_text = _("Off: speech to text keeps listening for your voice buttons only."),
                checked_func = function()
                    local ok, VC = pcall(require, "apps/kos/voicecommands")
                    return ok and VC.state.dictation
                end,
                callback = function()
                    local ok, VC = pcall(require, "apps/kos/voicecommands")
                    if ok then VC.state.dictation = not VC.state.dictation end
                end,
            },
            {
                text = _("Write everything I say (speech to text)"),
                help_text = _("While the voice wave listens, every sentence is written down on this phone by Whisper (inside the APK; Persian, English, Italian, German… detected by itself) into Q/voice/transcript.jsonl and the day's subtitles in Q/srt.\n\nIt is tidied: \"um\", \"اِم\" and repeated words go, your own terms stay and are written your way. List them in Q/voice/glossary.txt, one per line (\"KOReader\", or \"intel ij => IntelliJ\" for what Whisper mishears). What was heard exactly is kept as \"raw\". Audio is not kept unless \"Keep the sound around speech\" is on."),
                checked_func = function() return G_reader_settings:nilOrTrue("voice_stt_stream") end,
                callback = function()
                    local on = not G_reader_settings:nilOrTrue("voice_stt_stream")
                    G_reader_settings:saveSetting("voice_stt_stream", on)
                    if not on then callVoid("speechStreamStop")
                    elseif Runtime.on then callInt("speechStreamStart") end
                end,
            },
            {
                text = _("Keep the sound around speech"),
                help_text = _("When someone speaks, the sound is kept in Q/rec/<day>/<time>.wav, from 30 seconds before until 30 seconds without speech (speech in those 30 seconds keeps it going), with what was said in a .srt beside it. Q/rec/sessions.jsonl notes each start, extension and end.\n\nOff by default: it keeps the voices of everyone near the phone. About 2 MB a minute."),
                checked_func = function() return G_reader_settings:isTrue("voice_record") end,
                callback = function()
                    local on = not G_reader_settings:isTrue("voice_record")
                    G_reader_settings:saveSetting("voice_record", on)
                    if not on then callVoid("recordingStop")
                    elseif Runtime.on then callInt("recordingStart") end
                end,
            },
            {
                text = _("Write what I meant (tidy)"),
                help_text = _("Takes the last thing you said (sounds + words) and writes it cleaned up: fillers, stutters and false starts removed, your own terms (Q/voice/glossary.tsv) and quotes (Q/refs) kept exactly. You see it first and choose to write it. Uses the PC backend when one is on, else the local model."),
                callback = function()
                    local ok_vc, VoiceCompose = pcall(require, "apps/kos/voicecompose")
                    local q_root = require("apps/kos/qfractal").here()
                    if ok_vc then VoiceCompose.tidyLast(q_root) end
                end,
            },
            {
                text = _("This device is a backend for other phones"),
                help_text = _("For the PC (this app in an Android emulator): announces itself in Q/.sync/backends and answers other phones' writing jobs (Q/.sync/jobs) with its local language model."),
                checked_func = function() return G_reader_settings:isTrue("voice_backend") end,
                callback = function() G_reader_settings:flipNilOrFalse("voice_backend") end,
            },
            {
                text = _("Write sounds (IPA)"),
                help_text = _("Always on: every sound the microphone hears is written down as IPA, on this phone, in Q/voice/ipa/<phone>.stream (a short pause is |, the end of speech is ‖). Nothing is decided about language or words here, so nothing is cut. Audio is not kept.\n\nModel: Allosaurus (GPL-3.0) inside the APK. Put your own *.uipa model in Q/.q/models/ipa/ and the newest one is used instead."),
                checked_func = function() return G_reader_settings:isTrue("voice_ipa_stream") end,
                callback = function()
                    local on = not G_reader_settings:isTrue("voice_ipa_stream")
                    G_reader_settings:saveSetting("voice_ipa_stream", on)
                    if on then Ipa.start() else Ipa.stop() end
                end,
            },
            {
                text = _("Voice buttons…"),
                help_text = _("Your own words or sounds, each bound to a function: an action, an app, writing on/off… Say it at the start of a sentence and it runs instead of being written."),
                callback = function()
                    local ok, VC = pcall(require, "apps/kos/voicecommands")
                    if ok then VC.showList(require("apps/kos/qfractal").here()) end
                end,
            },
            {
                text = _("Show Home-return arrow"),
                help_text = _("Keeps a left return arrow (↩) in the bottom strip that always takes you back to the start page."),
                checked_func = function() return StartPage and StartPage.arrowEnabled() end,
                callback = function()
                    local next_val = not (StartPage and StartPage.arrowEnabled())
                    G_reader_settings:saveSetting("kos_home_arrow", next_val)
                    Runtime.updateStrip()
                end,
            },
            {
                text_func = function() return _("Strip height: ") .. (G_reader_settings:readSetting("voicewave_height") or 56) .. " dp" end,
                keep_menu_open = true,
                enabled_func = function() return not wantsTaskbar() end, -- the taskbar has its own height
                callback = function(tmi)
                    local SpinWidget = require("ui/widget/spinwidget")
                    UIManager:show(SpinWidget:new{
                        title_text = _("Voice wave height"),
                        value = G_reader_settings:readSetting("voicewave_height") or 56,
                        value_min = 32, value_max = 160, value_step = 4, unit = "dp", default_value = 56,
                        callback = function(s)
                            G_reader_settings:saveSetting("voicewave_height", s.value)
                            if Runtime.on or Runtime.strip then Runtime.showStrip() end
                            if tmi then tmi:updateItems() end
                        end,
                    })
                end,
            },
        },
    }
end

-- The taskbar draws the voice through this, also where every window has a taskbar of its own (e-ink, rotated).
do
    local ok, Taskbar = pcall(require, "apps/kos/wintaskbar")
    if ok then
        Taskbar.voice = {
            shown = Runtime.enabled,
            paint = function(bb, rect, bg) paintVoice(bb, rect, bg, Runtime) end,
            tap = dictate,
        }
    end
end

-- for the tests and other plugins
VoiceWave.Runtime = Runtime
VoiceWave.Wave = Wave

return VoiceWave
