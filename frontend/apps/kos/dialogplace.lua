-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
A program's dialogs open where its last dialog was closed: the eye and the finger are there already, and less
of the screen has to be painted again.

The place is the dialog's middle as shares of the screen, one per program (setting kos_dialog_places), written when a
dialog closes that the user had moved. The next dialog is put there and kept inside the screen, above an
open keyboard. Menus that belong to a button or a finger (movable.anchor) and passing notices stay where they are.
Setting kos_dialogs_keep_place, default on.

`offset` and `middle` are pure (tests/kos/dialogplacetest.lua).
]]

local DialogPlace = {}

--- How far to move a dialog of size w × h, painted at x, y without this, so that its middle comes to `place` = { x, y }
-- (shares), inside width × height.
function DialogPlace.offset(place, width, height, limit, x, y, w, h)
    local function fit(middle, size, room) return math.max(0, math.min(math.floor(middle - size / 2 + 0.5), room - size)) end
    return fit(place.x * width, w, width) - x, fit(place.y * height, h, math.min(limit, height)) - y
end

function DialogPlace.middle(r, width, height)
    return { x = (r.x + r.w / 2) / width, y = (r.y + r.h / 2) / height }
end

local function enabled() return G_reader_settings ~= nil and G_reader_settings:nilOrTrue("kos_dialogs_keep_place") end

-- The program the user is in: its dialogs belong to it.
local function program()
    local Windows = package.loaded["apps/kos/windows"]
    for _, w in ipairs(Windows and Windows.list or {}) do
        if w.kos_app and Windows.isActive(w) then return w.kos_app.id end
    end
    local Reader = package.loaded["apps/reader/readerui"]
    return Reader and Reader.instance and "book" or "files"
end

local function screen()
    local Screen = require("device").screen
    return Screen:getWidth(), Screen:getHeight()
end

--- Called by MovableContainer when it paints a dialog for the first time.
function DialogPlace.apply(movable, x, y)
    local d = movable._kos_place
    movable._kos_place = nil
    local place = (G_reader_settings:readSetting("kos_dialog_places") or {})[d.app]
    if not place then return end
    local width, height = screen()
    d.dx, d.dy = DialogPlace.offset(place, width, height, d.limit or height, x, y, movable.dimen.w, movable.dimen.h)
    movable._moved_offset_x, movable._moved_offset_y = d.dx, d.dy
end

local function opens(widget)
    local m = widget.movable
    if type(m) ~= "table" or m.anchor or m.unmovable or widget.toast or widget.covers_fullscreen or not enabled() then return end
    local region = widget[1] and widget[1] ~= m and widget[1].dimen -- a text dialog leaves the keyboard's height free
    widget._kos_dialog = { app = program(), dx = 0, dy = 0, limit = region and region.h }
    m._kos_place = widget._kos_dialog
end

local function closes(widget)
    local d, m = widget._kos_dialog, widget.movable
    widget._kos_dialog = nil
    if not (d and m and m.dimen) then return end
    if m._moved_offset_x == d.dx and m._moved_offset_y == d.dy then return end -- not moved by the user
    local places = G_reader_settings:readSetting("kos_dialog_places") or {}
    places[d.app] = DialogPlace.middle(m.dimen, screen())
    G_reader_settings:saveSetting("kos_dialog_places", places)
end

function DialogPlace.install()
    local UIManager = require("ui/uimanager")
    if UIManager._kos_dialog_places then return end
    UIManager._kos_dialog_places = true
    local show, close = UIManager.show, UIManager.close
    function UIManager:show(widget, ...)
        if widget then pcall(opens, widget) end
        return show(self, widget, ...)
    end
    function UIManager:close(widget, ...)
        if widget and widget._kos_dialog then pcall(closes, widget) end
        return close(self, widget, ...)
    end
end

return DialogPlace
