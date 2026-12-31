-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local K = dofile("frontend/apps/kos/keyjump.lua")
assert(K.normalize("  Open windows… ›") == "open windows")
assert(K.matches("Open windows", "win") and K.matches("Open windows", "OPE") and not K.matches("Open windows", "x"))
local items = { { label = "Quit" }, { label = "Gemma" }, { label = "Geometry" }, { label = "Open windows" }, { label = "Go" } }
local what, it = K.pick(items, "q"); assert(what == "press" and it.label == "Quit")
what, it = K.pick(items, "g"); assert(what == "wait" and #it == 3)
what, it = K.pick(items, "ge"); assert(what == "wait" and #it == 2)
what, it = K.pick(items, "gemm"); assert(what == "press" and it.label == "Gemma")
what, it = K.pick(items, "go"); assert(what == "press" and it.label == "Go", "exact label wins")
what, it = K.pick(items, "w"); assert(what == "press" and it.label == "Open windows", "a later word")
assert(K.pick(items, "z") == "none")
assert(K.pick({ { label = "OK" }, { label = "OK" } }, "o") == "press")
-- widget tree: a window with a button table, a disabled button and a menu item
local pressed = {}
local function button(text, enabled) return { text = text, enabled = enabled, onTapSelectButton = function(self) pressed[#pressed + 1] = self.text end } end
local menu = { onMenuSelect = function(_, e) pressed[#pressed + 1] = "menu:" .. e.text end }
local tree = { { { button("Quit"), button("Save", false) }, { button("Gemma") } }, { text = "Recent files", menu = menu, entry = { text = "Recent files" } } }
local found = K.collect(tree)
assert(#found == 3 and found[1].label == "Quit" and found[3].label == "Recent files", "disabled buttons are skipped")
assert(not K.editing(tree))
assert(K.editing({ tree, { { addChars = function() end, focused = true } } }), "a focused text field means typing")
assert(not K.editing({ { addChars = function() end, focused = true, readonly = true } }))
-- keys
assert(K.keyChar({ key = "Q", modifiers = {} }) == "q")
local c, ctrl = K.keyChar({ key = "Q", modifiers = { Ctrl = true } }); assert(c == "q" and ctrl)
assert(K.keyChar({ key = "Q", modifiers = { Alt = true } }) == nil and K.keyChar({ key = "Home", modifiers = {} }) == nil)
-- install on a fake UIManager
G_reader_settings = { nilOrTrue = function() return true end }
package.preload["ui/widget/notification"] = function() return { notify = function() end } end
local passed = {}
local UI = { _window_stack = { { widget = tree } }, sendEvent = function(_, ev) passed[#passed + 1] = ev end }
K.install(UI)
local function key(k, mods) return { handler = "onKeyPress", args = { { key = k, modifiers = mods or {} } } } end
UI:sendEvent(key("Q")); assert(pressed[#pressed] == "Quit" and #passed == 0, "Q presses Quit, not passed on")
UI:sendEvent(key("R")); assert(pressed[#pressed] == "menu:Recent files")
UI:sendEvent(key("Z")); assert(#passed == 1, "no match: the app gets the key")
UI._window_stack[2] = { widget = { tree, { addChars = function() end, focused = true } } }
local n = #pressed
UI:sendEvent(key("Q")); assert(#pressed == n and #passed == 2, "typing in a text field: letters are letters")
UI:sendEvent(key("Q", { Ctrl = true })); assert(pressed[#pressed] == "Quit", "Ctrl+Q still presses it")
UI:sendEvent({ handler = "onGesture", args = {} }); assert(#passed == 3, "other events untouched")
print("key jump ok")
