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

local function glowColor(u, k)
    local n = #GLOW_STOPS - 1
    local f = math.min(n - 1e-6, math.max(0, u * n))
    local i = math.floor(f)
    local t = f - i
    local a, b = GLOW_STOPS[i + 1], GLOW_STOPS[i + 2]
    return rgb({ a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }, k)
end

--- The strip: paints itself into the reserved rows of the full screen buffer, never into the
-- content viewport. Taps on the left Home-return arrow go straight back to the start page;
-- every other event passes down to the windows under it in the stack.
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

function Strip:onScreenResize()
    self:currentRect()
    UIManager:setDirty(self, "ui")
    return false
end

function Strip:onSetDimensions()
    return self:onScreenResize()
end

function Strip:onGesture(ges)
    if not (StartPage and StartPage.arrowEnabled()) then return false end
    if type(ges) ~= "table" or ges.ges ~= "tap" or not ges.pos then return false end
    local rect = self:currentRect()
    if StartPage.hitTest(rect, ges.pos.x, ges.pos.y) then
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
    return false
end

function Strip:paintTo()
    local rect = self:currentRect()
    local bb = Screen.full_bb
    if not (rect and rect.h > 0 and bb) then return end
    local rt = self.runtime
    local st = rt.wave
    local x0, y0, w, h = rect.x, rect.y, rect.w, rect.h
    local ok_m, Material = pcall(require, "apps/kos/material")
    local ok_t, Theme = pcall(require, "apps/kos/theme")
    local theme = ok_t and Theme.default() or {}
    local strip_bg = (ok_m and Material and theme.style ~= "classic")
        and Material.tone(5, theme.grayTint or "cool")
        or { 0, 0, 0 }
    bb:paintRectRGB32(x0, y0, w, h, rgb(strip_bg))
    -- 1px Material Institutional Gray specular top hairline
    if ok_m and Material and theme.style ~= "classic" then
        local rim = Material.tone(22, theme.grayTint or "cool")
        bb:paintRectRGB32(x0, y0, w, 1, rgb(rim))
    end

    if rt.on then
        -- glow: rows fading upwards from the bottom edge, colour shifting along the width
        local glow = Wave.glow(st)
        if glow > 0.02 then
            local glow_h = math.floor(h * (0.35 + 0.65 * glow))
            local segments = 12
            local seg_w = math.ceil(w / segments)
            local drift = (rt.t * 0.15) % 1
            for r = 0, glow_h - 1, 2 do
                local k = glow * (1 - r / glow_h) ^ 2 * 0.85
                if k > 0.02 then
                    for s = 0, segments - 1 do
                        local u = ((s + 0.5) / segments + drift) % 1
                        bb:paintRectRGB32(x0 + s * seg_w, y0 + h - 1 - r - 1, math.min(seg_w, w - s * seg_w), 2, glowColor(u, k))
                    end
                end
            end
        end

        -- the four pills
        local pill_w = math.max(6, math.floor(h * 0.2))
        local gap = math.max(4, math.floor(pill_w * 0.7))
        local heights = st.active and Wave.bars(st, rt.t) or { 0, 0, 0, 0 }
        local bright = st.active and 1 or 0.45
        for i, p in ipairs(Wave.layout(w, h, heights, pill_w, gap)) do
            local color = rgb(PILL_COLORS[i], bright)
            for row = 0, p.h - 1 do
                local inset = Wave.pillInset(row, p.w, p.h)
                if p.w - 2 * inset > 0 then
                    bb:paintRectRGB32(x0 + p.x + inset, y0 + p.y + row, p.w - 2 * inset, 1, color)
                end
            end
        end
    end

    -- Always-visible Home-return arrow (↩) in the dedicated left slot (zero overlap with pills)
    if StartPage and StartPage.arrowEnabled() then
        local btn = StartPage.buttonRect(rect)
        if btn then
            local icon_size = math.max(18, math.min(math.floor(btn.h * 0.44), math.floor(btn.w * 0.48)))
            local pad_x = math.max(8, math.floor((btn.w - icon_size) * 0.28))
            local pad_y = math.max(6, math.floor((btn.h - icon_size) * 0.24))
            local pill_x = btn.x + pad_x
            local pill_y = btn.y + pad_y
            local pill_w = math.max(icon_size + 8, btn.w - 2 * pad_x)
            local pill_h = math.max(icon_size + 8, btn.h - 2 * pad_y)
            local arrow_rgb = { 0xEE, 0xEE, 0xEE }
            if ok_m and Material and theme.style ~= "classic" then
                local pill_bg = Material.tone(15, theme.grayTint or "cool")
                local solved = Material.solveContrast(pill_bg, theme.contrastMode or "balanced", theme.grayTint or "cool")
                bb:paintRectRGB32(pill_x, pill_y, pill_w, pill_h, rgb(pill_bg))
                bb:paintRectRGB32(pill_x, pill_y, pill_w, 1, rgb(solved.rim))
                arrow_rgb = solved.fg
            end
            local ix = pill_x + math.floor((pill_w - icon_size) / 2)
            local iy = pill_y + math.floor((pill_h - icon_size) / 2)
            local arrow_col = rgb(arrow_rgb)
            for _i, r in ipairs(StartPage.arrowRects(icon_size)) do
                bb:paintRectRGB32(ix + r[1], iy + r[2], r[3], r[4], arrow_col)
            end
        end
    end
end

---------------------------------------------------------------- runtime (one for the whole app)

-- The file manager and the reader each create the plugin; the microphone, the strip and the
-- timer belong to the app, so they live here, once.
local Runtime = { on = false, wave = Wave.new(), t = 0, strip = nil, painted_idle = false }

function Runtime.enabled()
    return G_reader_settings:nilOrTrue("voicewave_enabled")
end

local function stripHeight()
    return Screen:scaleBySize(G_reader_settings:readSetting("voicewave_height") or 56)
end

function Runtime.showStrip()
    local Dock = require("ui/dock")
    local rect = Dock.setReserve(stripHeight())
    if not rect then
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
    Runtime.strip.dimen = Geom:new{ x = 0, y = 0, w = 1, h = 1 }
    return true
end

function Runtime.hideStrip()
    if Runtime.strip then
        UIManager:close(Runtime.strip)
        Runtime.strip = nil
    end
    require("ui/dock").setReserve(0)
end

local tick -- forward

local function needsStrip()
    return Runtime.on or (StartPage and StartPage.arrowEnabled())
end

function Runtime.start()
    if Runtime.on then return end
    local state = callInt("voiceStart")
    if state == nil then
        if StartPage and StartPage.arrowEnabled() then Runtime.showStrip() end
        UIManager:show(InfoMessage:new{ text = _("Voice wave needs the KOReader one-package APK (its launcher opens the microphone).") })
        return
    end
    if state == -1 then
        if StartPage and StartPage.arrowEnabled() then Runtime.showStrip() end
        UIManager:show(InfoMessage:new{ text = _("Microphone permission was refused. Allow it in Android Settings > Apps > koReaderSecondInstance > Permissions.") })
        return
    end
    Runtime.on = true
    Runtime.wave = Wave.new()
    Runtime.showStrip()
    logger.info("VoiceWave: on (start state", state, ")")
    UIManager:unschedule(tick)
    UIManager:scheduleIn(0.2, tick)
end

function Runtime.stop()
    if not Runtime.on then
        if not needsStrip() then Runtime.hideStrip() end
        return
    end
    Runtime.on = false
    UIManager:unschedule(tick)
    callVoid("voiceStop")
    if needsStrip() then
        if Runtime.strip then UIManager:setDirty(Runtime.strip, "ui") end
    else
        Runtime.hideStrip()
    end
    logger.info("VoiceWave: off")
end

local FRAME_ACTIVE = 1 / 15
local FRAME_IDLE = 1 / 6

tick = function()
    if not Runtime.on then
        if Runtime.enabled() then Runtime.start() end
        return
    end
    if not Runtime.enabled() then Runtime.stop(); return end
    local dt = Runtime.active_frame and FRAME_ACTIVE or FRAME_IDLE
    Runtime.t = Runtime.t + dt
    local level = callInt("voiceLevel")
    local db = (level and level > -1000) and level / 10 or nil
    local bands
    if db then
        local packed = callInt("voiceBands") or 0
        local b0 = packed % 1024
        local b1 = math.floor(packed / 1024) % 1024
        local b2 = math.floor(packed / 1048576) % 1024
        -- tilt: how the energy splits, 0..1 each
        local total = math.max(1, b0 + b1 + b2)
        bands = { 3 * b0 / total / 2, 3 * b1 / total / 2, 3 * b2 / total / 2 }
    end
    local st = Wave.step(Runtime.wave, db, bands, dt)
    local strip = Runtime.strip
    if strip then
        if st.active or st.amp > 0.01 then
            Runtime.painted_idle = false
            UIManager:setDirty(strip, "fast")
        elseif not Runtime.painted_idle then
            Runtime.painted_idle = true
            UIManager:setDirty(strip, "ui")
        end
    end
    Runtime.active_frame = st.active
    UIManager:scheduleIn(st.active and FRAME_ACTIVE or FRAME_IDLE, tick)
end

---------------------------------------------------------------- the plugin

local VoiceWave = WidgetContainer:extend{
    name = "voicewave",
    is_doc_only = false,
}

function VoiceWave:init()
    self.ui.menu:registerToMainMenu(self)
    if Device:isAndroid() then
        -- after the first screen is up: the dock needs a laid-out UI
        UIManager:nextTick(function() UIManager:scheduleIn(1, function()
            if Runtime.enabled() and not Runtime.on then
                Runtime.start()
            elseif StartPage and StartPage.arrowEnabled() and not Runtime.strip then
                Runtime.showStrip()
            end
        end) end)
    end
end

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
                help_text = _("The microphone stays open (Android shows its notification and the green dot). Only the loudness is measured: nothing is recorded or sent. While you talk, the strip along the bottom moves with your voice."),
                checked_func = function() return Runtime.enabled() and Runtime.on end,
                callback = function() self:toggle() end,
            },
            {
                text = _("Show Home-return arrow"),
                help_text = _("Keeps a left return arrow (↩) in the bottom strip that always takes you back to the start page."),
                checked_func = function() return StartPage and StartPage.arrowEnabled() end,
                callback = function()
                    local next_val = not (StartPage and StartPage.arrowEnabled())
                    G_reader_settings:saveSetting("kos_home_arrow", next_val)
                    if next_val then
                        Runtime.showStrip()
                        if Runtime.strip then UIManager:setDirty(Runtime.strip, "ui") end
                    elseif not Runtime.on then
                        Runtime.hideStrip()
                    elseif Runtime.strip then
                        UIManager:setDirty(Runtime.strip, "ui")
                    end
                end,
            },
            {
                text_func = function() return _("Strip height: ") .. (G_reader_settings:readSetting("voicewave_height") or 56) .. " dp" end,
                keep_menu_open = true,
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

-- for the tests and other plugins
VoiceWave.Runtime = Runtime
VoiceWave.Wave = Wave

return VoiceWave
