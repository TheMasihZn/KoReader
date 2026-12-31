-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- lua tools/corridor/gestureset_test.lua   (run from the koreader-kos root)
package.path = "frontend/?.lua;" .. package.path
local G = dofile("frontend/apps/kos/gestureset.lua")

local checks, failures = 0, 0
local function check(name, cond)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL " .. name) end
end

local lit = { hasFrontlight = function() return true end, hasNaturalLight = function() return false end }
local dark = { hasFrontlight = function() return false end, hasNaturalLight = function() return false end }

-- one default, Gestures-plugin form
local pd = G.pluginDefaults(lit)
check("left up = brighter", pd.one_finger_swipe_left_edge_up and pd.one_finger_swipe_left_edge_up.increase_frontlight == 0)
check("left down = dimmer", pd.one_finger_swipe_left_edge_down.decrease_frontlight == 0)
check("no warmth without natural light", pd.one_finger_swipe_right_edge_up == nil)
check("no light gestures without a light", next(G.pluginDefaults(dark)) == nil)

-- edges are measured on the surface, not the screen
local pane = { x = 600, y = 100, w = 400, h = 800 } -- a pane on the right half
local function swipe(x, y, dir) return { ges = "swipe", pos = { x = x, y = y }, direction = dir } end
check("pane left edge up", G.edgeGesture(swipe(610, 500, "north"), pane) == "one_finger_swipe_left_edge_up")
check("pane left edge down", G.edgeGesture(swipe(640, 500, "south"), pane) == "one_finger_swipe_left_edge_down")
check("middle of pane: none", G.edgeGesture(swipe(800, 500, "north"), pane) == nil)
check("outside pane: none", G.edgeGesture(swipe(100, 500, "north"), pane) == nil)
check("pane right edge", G.edgeGesture(swipe(995, 500, "south"), pane) == "one_finger_swipe_right_edge_down")
check("pane top edge", G.edgeGesture(swipe(800, 110, "east"), pane) == "one_finger_swipe_top_edge_right")
check("pane bottom edge", G.edgeGesture(swipe(800, 895, "west"), pane) == "one_finger_swipe_bottom_edge_left")
check("sideways on left edge: none", G.edgeGesture(swipe(610, 500, "east"), pane) == nil)
check("taps: none", G.edgeGesture({ ges = "tap", pos = { x = 610, y = 500 } }, pane) == nil)

-- every placed surface gets a copy of the default it can change locally
local overrides = {}
local a = G.forSurface("notes", overrides, lit)
a.one_finger_swipe_left_edge_up.increase_frontlight = 99 -- mutating the copy
check("copy does not touch the default", G.DEFAULT.one_finger_swipe_left_edge_up.action.increase_frontlight == 0)
overrides = G.setOverride(overrides, "notes", "one_finger_swipe_left_edge_up", { show_frontlight_dialog = true })
overrides = G.setOverride(overrides, "notes", "one_finger_swipe_left_edge_down", false)
local notes = G.forSurface("notes", overrides, lit)
local files = G.forSurface("files", overrides, lit)
check("override applies to its surface", notes.one_finger_swipe_left_edge_up.show_frontlight_dialog == true)
check("override can switch one off", notes.one_finger_swipe_left_edge_down == false)
check("other surfaces keep the default", files.one_finger_swipe_left_edge_up.increase_frontlight == 0)
check("actionFor: off is nil", G.actionFor(swipe(610, 500, "south"), pane, "notes", overrides, lit) == nil)
local act, id = G.actionFor(swipe(610, 500, "north"), pane, "files", overrides, lit)
check("actionFor: default action", act and act.increase_frontlight == 0 and id == "one_finger_swipe_left_edge_up")
G.reset(overrides, "notes")
check("reset back to default", G.forSurface("notes", overrides, lit).one_finger_swipe_left_edge_up.increase_frontlight == 0)

-- Q/gestures.json: written from the default the first time, then read back as the default
local files_on_disk = {}
local fake_io = {
    read = function(p) return files_on_disk[p] end,
    write = function(p, s) files_on_disk[p] = s end,
    encode = function(t) return t end, -- keep the table, the test decodes it as is
    decode = function(t) return t end,
}
local set = G.load("/q/gestures.json", fake_io)
check("first load writes the default", files_on_disk["/q/gestures.json"] ~= nil and set == G.DEFAULT)
files_on_disk["/q/gestures.json"] = { gestures = {
    one_finger_swipe_left_edge_up = { action = { show_frontlight_dialog = true } },
    one_finger_swipe_top_edge_right = { action = { toggle_night_mode = true } },
} }
G.load("/q/gestures.json", fake_io)
local edited = G.forSurface("any", nil, lit)
check("edited default: left edge", edited.one_finger_swipe_left_edge_up.show_frontlight_dialog == true)
check("edited default: top edge", edited.one_finger_swipe_top_edge_right.toggle_night_mode == true)
check("edited default reaches the Gestures plugin", G.pluginDefaults(lit).one_finger_swipe_top_edge_right.toggle_night_mode == true)
files_on_disk["/q/gestures.json"] = "broken"
fake_io.decode = function() error("bad json") end
check("broken file: default kept", G.load("/q/gestures.json", fake_io) == G.DEFAULT)

print(string.format("gestureset: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
