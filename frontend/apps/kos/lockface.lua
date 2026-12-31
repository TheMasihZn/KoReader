-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
UniOS's lock screen on a Kindle and other paper screens: the face the user made on the phone (Q/lockScreen, see
apps/kos/face.lua) is the sleep picture and stays on the panel while the device sleeps, which costs nothing. Every few
minutes the device wakes for a moment and draws it anew.

A Kindle has no Android widgets and no live pages: it shows the picture the phone took of them last.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Face = require("apps/kos/face")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local RenderImage = require("ui/renderimage")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local rapidjson = require("rapidjson")
local Screen = Device.screen

local LockFace = {}

--- Q/lockScreen, wherever Q lies on this device.
function LockFace.folder()
    local home = require("apps/kos/home").get()
    for _i, q in ipairs{ require("apps/kos/qfractal").here(), home, home .. "/Q", "/mnt/us/Q" } do
        if lfs.attributes(q .. "/lockScreen", "mode") == "directory" then return q .. "/lockScreen" end
    end
end

--- The face for this size of screen, and true when the user made it.
function LockFace.load(w, h)
    local dir = LockFace.folder()
    for _i, name in ipairs(dir and Face.names(w, h) or {}) do
        local f = io.open(dir .. "/" .. name)
        if f then
            local ok, t = pcall(rapidjson.decode, f:read("*a"))
            f:close()
            local face = ok and Face.check(t)
            if face then return face, true end
            logger.warn("lockface: not a face:", name)
        end
    end
    return Face.first(), false
end

local function read(path)
    local f = io.open(path)
    local s = f and f:read(4000)
    if f then f:close() end
    return s and s:gsub("%s+$", "") or "?"
end

local function value(name, arg)
    local power = Device:getPowerDevice()
    if name == "battery" then return power:getCapacity() end
    if name == "charging" then return power:isCharging() and (arg ~= "" and arg or "charging") or "" end
    if name == "file" then return read(arg:sub(1, 1) == "/" and arg or (LockFace.folder() or ".") .. "/" .. arg) end
    -- the phone's own: it knows them, this device doesn't
    if name == "alarm" or name == "notifications" or name == "playing" or name == "url" then return "" end
end

local Picture = Widget:extend{ face = nil, width = nil, height = nil }

function Picture:init() self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height } end
function Picture:getSize() return self.dimen end

--- Ink on paper where a shining screen has light on black, unless the user wants the black of the phone.
function Picture:color(s)
    local r, g, b, a = Face.color(s)
    if self.turned then r, g, b = Face.ink(r, g, b) end
    return r, g, b, a
end

--- For rectangles and letters: a grey on a grey panel.
function Picture:paint(s)
    local r, g, b = self:color(s)
    if Screen:isColorEnabled() then return Blitbuffer.ColorRGB32(r, g, b, 0xFF) end
    return Blitbuffer.Color8(math.floor(0.299 * r + 0.587 * g + 0.114 * b + 0.5))
end

function Picture:fill(bb, x, y, w, h, s)
    local r, g, b, a = self:color(s)
    if a < 255 then bb:blendRectRGB32(x, y, w, h, Blitbuffer.ColorRGB32(r, g, b, a))
    elseif Screen:isColorEnabled() then bb:paintRectRGB32(x, y, w, h, Blitbuffer.ColorRGB32(r, g, b, 0xFF))
    else bb:paintRect(x, y, w, h, self:paint(s)) end
end

--- A font whose letters are px pixels high; getFace counts in its own points.
local function letters(px) return Font:getFace("cfont", math.max(1, px * 1000 / Screen:scaleBySize(1000))) end

function Picture:text(bb, l, x, y, w, h)
    local said = Face.fill(l.text, os.date("*t"), value)
    local rows = Face.rows(l.text, said)
    local all = {}
    for s in (said .. "\n"):gmatch("(.-)\n") do all[#all + 1] = s end
    local bold = l.weight == "bold"
    local wide = 0
    for _i, s in ipairs(all) do
        local t = TextWidget:new{ text = s:gsub("%d", "0"), face = letters(100), bold = bold, padding = 0 }
        wide = math.max(wide, t:getSize().w)
        t:free()
    end
    local size = Face.size(w, h, rows, wide)
    local row = size * Face.LINE
    local top = (#all == 1 and rows == 1) and (h - row) / 2 or 0
    for _i, s in ipairs(all) do
        if s ~= "" and top + row <= h + 1 then
            local t = TextWidget:new{ text = s, face = letters(math.floor(size)), bold = bold, padding = 0, max_width = w, fgcolor = self:paint(l.color), auto_para_direction = true }
            local d = t:getSize()
            local left = l.align == "left" and 0 or l.align == "right" and w - d.w or math.floor((w - d.w) / 2)
            t:paintTo(bb, x + left, y + math.floor(top + (row - d.h) / 2))
            t:free()
        end
        top = top + row
    end
end

function Picture:picture(bb, l, x, y, w, h)
    local name = (l.kind == "widget" or l.kind == "page") and l.shot or l.file
    local dir = LockFace.folder()
    if name == "" or not (dir or name:sub(1, 1) == "/") then return end
    local path = name:sub(1, 1) == "/" and name or dir .. "/" .. name
    if lfs.attributes(path, "mode") ~= "file" then return end
    local ok, b = pcall(RenderImage.renderImageFile, RenderImage, path, false)
    if not ok or not b then logger.warn("lockface: no picture:", path) return end
    local by = math.min(w / b:getWidth(), h / b:getHeight())
    local pw, ph = w, h
    if l.kind ~= "drawing" then pw, ph = math.max(1, math.floor(b:getWidth() * by)), math.max(1, math.floor(b:getHeight() * by)) end
    if pw ~= b:getWidth() or ph ~= b:getHeight() then b = RenderImage:scaleBlitBuffer(b, pw, ph, true) end
    -- straight alpha of a PNG; RenderImage gives it back that way
    bb:alphablitFrom(b, x + math.floor((w - pw) / 2), y + math.floor((h - ph) / 2), 0, 0, pw, ph)
    b:free()
end

function Picture:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    self.turned = Face.dark(self.face.background) and Device:hasEinkScreen() and G_reader_settings:nilOrTrue("kos_lockface_ink")
    self:fill(bb, x, y, self.width, self.height, self.face.background)
    for _i, l in ipairs(self.face.layers) do
        local lx, ly, w, h = Face.place(l, self.width, self.height)
        local ok, err = pcall(function() -- one broken layer must not keep the device from sleeping
            if l.kind == "text" then self:text(bb, l, x + lx, y + ly, w, h)
            elseif l.kind == "box" then self:fill(bb, x + lx, y + ly, w, h, l.color)
            else self:picture(bb, l, x + lx, y + ly, w, h) end
        end)
        if not ok then logger.warn("lockface:", l.kind, err) end
    end
    if Screen.night_mode then bb:invertRect(x, y, self.width, self.height) end -- the panel turns it back
end

function LockFace.widget(w, h) return Picture:new{ face = LockFace.load(w, h), width = w, height = h } end

-- ---- while the device sleeps

local shown, count

--- The alarm rang: draw it anew, now and then with a flash that clears the paper of its ghosts, and set the next alarm.
local function again()
    if not shown then return end
    shown.face = LockFace.load(shown.width, shown.height) -- it may have come over from the phone meanwhile
    count = count + 1
    UIManager:setDirty("all", count % 6 == 0 and "full" or "ui")
    UIManager:forceRePaint()
    LockFace.alarm()
end

function LockFace.alarm()
    if not (shown and Device.wakeup_mgr) then return end
    Device.wakeup_mgr:addTask(Face.wait(os.date("*t"), shown.face.minutes), again)
end

--- For ui/screensaver.lua: the device goes to sleep.
function LockFace.asleep(w, h)
    LockFace.awake()
    shown, count = LockFace.widget(w, h), 0
    LockFace.alarm()
    return shown
end

function LockFace.awake()
    if shown and Device.wakeup_mgr then Device.wakeup_mgr:removeTasks(nil, again) end
    shown = nil
end

return LockFace
