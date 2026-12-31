-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Key jump: a key press is a way to press what you are looking at.

Rule (Masih, 30 Nov 2026): unless a text field is actively being edited, we are not typing and do not intend to
type, so a plain key press means the same as Ctrl + that key: it presses the button on screen whose label starts
with it. Pressing Q presses "Quit" (or "Quantum notes"). While a text field is being edited, letters type as
usual, and Ctrl + letters reach the buttons instead.

    q          -> the only button starting with "q" is pressed
    g, e       -> two buttons start with "g": wait for the next letter, "ge" leaves "Gemma", pressed
    letters that match no button go on to the app as before (Home then opens its input line)

A label matches when the typed letters start the label or any word in it ("ope" matches "Open windows",
"win" also matches it). The typed letters are forgotten after KeyJump.TIMEOUT seconds without a key.
Setting kos_keyjump (default on).

Pure part (no KOReader):   KeyJump.normalize(label), KeyJump.matches(label, typed), KeyJump.pick(items, typed)
On the device:             KeyJump.install(UIManager)  (done by the Home app)
]]

local KeyJump = { TIMEOUT = 1.5 }

function KeyJump.normalize(s)
    s = tostring(s or ""):lower()
    -- keep letters (any script), digits and spaces; drop punctuation and symbols such as … › ✓
    s = s:gsub("[%p]", " "):gsub("[\226][\128-\191][\128-\191]", " "):gsub("%s+", " ")
    return (s:gsub("^ ", ""):gsub(" $", ""))
end

function KeyJump.matches(label, typed)
    local l, t = KeyJump.normalize(label), KeyJump.normalize(typed)
    if t == "" or l == "" then return false end
    if l:sub(1, #t) == t then return true end
    for w in l:gmatch("%S+") do
        if w:sub(1, #t) == t then return true end
    end
    return false
end

--- items = { { label = "Quit", ... }, ... }. Returns "press", item  |  "wait", candidates  |  "none".
-- A label that starts with the typed letters wins over one where only a later word does.
function KeyJump.pick(items, typed)
    local start, word = {}, {}
    local t = KeyJump.normalize(typed)
    for _, it in ipairs(items) do
        local l = KeyJump.normalize(it.label)
        if l ~= "" and t ~= "" then
            if l:sub(1, #t) == t then start[#start + 1] = it
            elseif KeyJump.matches(l, t) then word[#word + 1] = it end
        end
    end
    local pool = #start > 0 and start or word
    if #pool == 0 then return "none" end
    if #pool == 1 then return "press", pool[1] end
    for _, it in ipairs(pool) do
        if KeyJump.normalize(it.label) == t then return "press", it end
    end
    -- the same label twice (two "OK" in a stack): the first in reading order
    local same = true
    for i = 2, #pool do if KeyJump.normalize(pool[i].label) ~= KeyJump.normalize(pool[1].label) then same = false end end
    if same then return "press", pool[1] end
    return "wait", pool
end

---------------------------------------------------------------- the widget tree

local function labelOf(w)
    if type(w.text) == "string" and w.text ~= "" then return w.text end
    if type(w.app) == "table" and type(w.app.title) == "string" then return w.app.title end
    if type(w.text_func) == "function" then
        local ok, t = pcall(w.text_func)
        if ok and type(t) == "string" then return t end
    end
    return nil
end

local function pressable(w)
    if w.enabled == false then return false end
    return w.onTapSelectButton or w.onTapRow or w.onTapTile or (w.menu and w.entry) or w.callback
end

--- Every pressable widget with a label under `root`, in reading order (depth first).
function KeyJump.collect(root, out, seen)
    out, seen = out or {}, seen or {}
    if type(root) ~= "table" or seen[root] then return out end
    seen[root] = true
    local label = labelOf(root)
    if label and pressable(root) then out[#out + 1] = { label = label, widget = root } end
    for i = 1, #root do KeyJump.collect(root[i], out, seen) end
    for _, k in ipairs({ "layout", "buttontable", "title_bar", "item_group", "page_info", "content" }) do
        if type(root[k]) == "table" then KeyJump.collect(root[k], out, seen) end
    end
    return out
end

--- True when a text field in `root` is being edited (we are typing).
function KeyJump.editing(root, seen)
    seen = seen or {}
    if type(root) ~= "table" or seen[root] then return false end
    seen[root] = true
    if root.addChars and root.focused and not root.readonly then return true end
    if root.is_virtual_keyboard or root.inputbox then
        if root.inputbox and root.inputbox.focused then return true end
    end
    for i = 1, #root do if KeyJump.editing(root[i], seen) then return true end end
    for _, k in ipairs({ "_input_widget", "inputtext", "input_widget" }) do
        if type(root[k]) == "table" and KeyJump.editing(root[k], seen) then return true end
    end
    return false
end

function KeyJump.press(w)
    if w.onTapSelectButton then return w:onTapSelectButton() end
    if w.onTapRow then return w:onTapRow() end
    if w.onTapTile then return w:onTapTile() end
    if w.menu and w.entry and w.menu.onMenuSelect then return w.menu:onMenuSelect(w.entry) end
    if w.callback then return w.callback() end
end

--- A key that can jump: one letter or digit, no modifier other than Shift and Ctrl.
function KeyJump.keyChar(key)
    if type(key) ~= "table" or type(key.key) ~= "string" or #key.key ~= 1 then return nil end
    if not key.key:match("^%w$") then return nil end
    for mod, on in pairs(key.modifiers or {}) do
        if on and mod ~= "Shift" and mod ~= "Ctrl" then return nil end
    end
    return key.key:lower(), (key.modifiers and key.modifiers.Ctrl) and true or false
end

---------------------------------------------------------------- on the device

local function now()
    local ok, time = pcall(require, "ui/time")
    if ok and time and time.now then return time.to_s(time.now()) end
    return os.time()
end

function KeyJump.install(UIManager)
    if UIManager._kos_keyjump then return end
    UIManager._kos_keyjump = true
    local typed, last = "", 0
    local orig = UIManager.sendEvent
    UIManager.sendEvent = function(self, event)
        if event and event.handler == "onKeyPress" and G_reader_settings:nilOrTrue("kos_keyjump") then
            local ok, consumed = pcall(function()
                local ch, ctrl = KeyJump.keyChar(event.args and event.args[1])
                if not ch then return false end
                local top
                for i = #self._window_stack, 1, -1 do
                    local w = self._window_stack[i].widget
                    if not w.toast then top = w break end
                end
                if not top then return false end
                if not ctrl and KeyJump.editing(top) then return false end -- typing: letters are letters
                local t = now()
                if t - last > KeyJump.TIMEOUT then typed = "" end
                last = t
                local what, item = KeyJump.pick(KeyJump.collect(top), typed .. ch)
                if what == "press" then
                    typed = ""
                    KeyJump.press(item.widget)
                    return true
                elseif what == "wait" then
                    typed = typed .. ch
                    local Notification = require("ui/widget/notification")
                    Notification:notify(string.format("%s… (%d)", typed, #item))
                    return true
                end
                typed = ""
                return false
            end)
            if ok and consumed then return end
        end
        return orig(self, event)
    end
end

return KeyJump
