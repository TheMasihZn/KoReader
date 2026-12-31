-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Tests for frontend/apps/kos/dotpath.lua.  Run: texlua tools/corridor/dotpath_test.lua
package.path = "frontend/?.lua;" .. package.path
local D = require("apps/kos/dotpath")
local failures, count = 0, 0
local function check(cond, msg) count = count + 1; if not cond then failures = failures + 1; print("FAIL: " .. msg) end end
local function eq(a, b) return table.concat(a, "/") == table.concat(b, "/") end

-- Q7 = seven nested Q's; 3350 is a file in the 7th layer
local f, inside = D.resolve("Q7.3350")
check(#f == 7 and inside[1] == "3350", "Q7.3350: 7 folders then file 3350")
check(D.format(f, inside) == "Q7.3350", "direct form written back")
check(D.iterated("Q7.3350") == "Q.Q.Q.Q.Q.Q.Q.3350", "iterated form")
check(D.format((D.resolve("Q7.3350"))) == "Q7", "direct form of the folders")

-- Uppercase = folder, first lowercase starts the file, the rest is inside the file
f, inside = D.resolve("Q.Apps.Notes.fridge.1.latex")
check(eq(f, { "Q", "Apps", "Notes" }), "folders")
check(eq(inside, { "fridge", "1", "latex" }), "file and what is inside")

-- read forward in time: a single dot = one layer forward, a double dot = one layer back
local here = { "Q", "Apps", "Notes", "Drafts" }
check(eq((D.resolve("Apps.Notes..Music", { "Q" })), { "Q", "Apps", "Music" }), "into, into, back, into")
check(eq((D.resolve("....Music", here)), { "Q", "Apps", "Music" }), "two double dots = two back")
check(eq((D.resolve("..", here)), { "Q", "Apps", "Notes" }), "double dot = one back")
check(eq((D.resolve("-3.Music", here)), { "Q", "Music" }), "minus three = three back")
check(eq((D.resolve("+2.x", { "Q" })), { "Q", "Q", "Q" }), "plus two = two Q layers deeper")
check(D.resolve("......", { "Q", "A" }) == nil, "cannot go back past the first-level Q")
local _, ins = D.resolve("fridge.1..2", { "Q" })
check(eq(ins, { "fridge", "2" }), "inside a file, back steps out of the file's layers first")
check(D.iterated("Apps.Notes..Music") == "Apps.Notes..Music", "iterated form keeps the double dot")
check(D.iterated("....Music") == "....Music", "two back then a name")

-- cursor: procedural steps, current / selected / default, active directory drives the UI
local c = D.cursor({ "Q" })
local active
c.onActiveDirectory = function(to) active = to end
local step = c:go("Apps.Notes")
check(step and step.to == "Q.Apps.Notes", "step from the cursor")
check(active == "Q.Apps.Notes", "active directory changed, UI told")
step = c:go("....todo")
check(step.to == "Q" and c:where().selected == "Q.todo", "back two, select file todo")
local stop = c:stop(12.5)
check(stop.trail == "Apps.Notes....todo", "one trail: forward, forward, back, back, file")
local again = D.replay(stop.trail, { "Q" })
check(again:where().current == c:where().current and again:where().selected == c:where().selected, "reproducible from the trail")
c:go("Music.Old"); c:go("....Apps")
check(D.replay(c.trail, { "Q" }):where().current == c:where().current, "still reproducible after more moves")
check(c:stop().n == 2, "every stop makes a record")
check(c:reset().to == "Q", "reset to default")
check(D.toDisk({ "Q", "Apps", "Notes" }, "/sdcard/Q") == "/sdcard/Q/Apps/Notes", "active directory on disk")

-- reference table: an older version's address still resolves
local moves = D.loadMap('{"version":"0.6","from":"Q.Old","to":"Q.Apps"}\n{"version":"0.7","from":"Q3500","to":"Q3400"}\n')
check(#moves == 2, "two moves")
check(D.upgrade("Q3500.notes", moves) == "Q3400.notes", "Q3500 became Q3400")
check(D.upgrade("Q.Old.x", moves, "0.6") == "Q.Old.x", "written after the 0.6 move: not moved again")
check(D.upgrade("Q.Old.x", moves, "0.5") == "Q.Apps.x", "written before: moved")
check(D.upgrade("Q35000", moves) == "Q35000", "only whole names match")

print(string.format("dotpath: %d checks, %d failures", count, failures))
os.exit(failures == 0 and 0 or 1)
