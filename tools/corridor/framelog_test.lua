-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- TMPQ=<empty folder> lua tools/corridor/framelog_test.lua   (run from the koreader root)
package.path = "frontend/?.lua;" .. package.path
package.loaded.util = package.loaded.util or { makePath = function(p) os.execute("mkdir -p '" .. p .. "'") end }
local FL = dofile("frontend/apps/kos/framelog.lua")
local checks, failures = 0, 0
local function check(name, cond) checks = checks + 1; if not cond then failures = failures + 1; print("FAIL " .. name) end end

local line = FL.entry{ ts = "2026-12-22T16:40:01", ms = 1840.4, blit_ms = 35, kbd = "docked", vp = "0,0,1812x1400",
    windows = { { "Workspace", 12.2 }, { 'Virtual"Keyboard', 1790 } }, stack = 4 }
check("line", line == '{"ts":"2026-12-22T16:40:01","ms":1840,"blit_ms":35,"kbd":"docked","vp":"0,0,1812x1400","windows":[["Workspace",12],["Virtual\\"Keyboard",1790]],"stack":4}\n')
check("empty", FL.entry{} == '{"ts":"","ms":0,"blit_ms":0,"kbd":"closed","vp":"","windows":[],"stack":0}\n')

-- install on a fake UIManager/Screen: slow frames are written, fast ones not
_G.G_reader_settings = { readSetting = function(_, k) if k == "q_root" then return os.getenv("TMPQ") end end, isFalse = function() return false end }
package.loaded["device"] = { model = "Test Phone" }
package.loaded["apps/kos/kbdplace"] = { get = function() return { visible = true, mode = "docked" } end }
package.loaded["ui/time"] = nil
local clock = 0
package.loaded["ui/time"] = { now = function() return clock end, to_ms = function(t) return t end }
local Slow = { name = "Slow" }
function Slow:paintTo() clock = clock + 400 end
local Fast = { name = "Fast" }
function Fast:paintTo() clock = clock + 1 end
local UI = { _window_stack = { { widget = setmetatable({}, { __index = Fast }) }, { widget = setmetatable({}, { __index = Slow }) } } }
function UI:_repaint() for _, w in ipairs(self._window_stack) do w.widget:paintTo() end; Screen_refresh() end
local Screen = { refreshUIImp = function() clock = clock + 20 end }
function Screen_refresh() Screen:refreshUIImp() end
FL.install(UI, Screen)
UI:_repaint()
check("paintTo restored", rawget(UI._window_stack[2].widget, "paintTo") == nil)
local f = io.open(os.getenv("TMPQ") .. "/logs/frames/Test-Phone-" .. os.date("%Y-%m-%d") .. ".jsonl", "rb")
local text = f and f:read("*a") or ""
if f then f:close() end
check("slow frame written", text:find('"ms":421', 1, true) and text:find('"blit_ms":20', 1, true) and text:find('["Slow",400]', 1, true) and text:find('"kbd":"docked"', 1, true))
UI._window_stack[2] = nil
UI:_repaint()
f = io.open(os.getenv("TMPQ") .. "/logs/frames/Test-Phone-" .. os.date("%Y-%m-%d") .. ".jsonl", "rb")
local text2 = f:read("*a"); f:close()
check("fast frame not written", text2 == text)

print(string.format("framelog: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
