-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
local R = dofile("frontend/apps/kos/eventreminders.lua")
local list = {}
assert(R.add(list, { text = "Drink water", on = "resume" }))
assert(R.add(list, { text = "Plug in", on = "notcharging", once = true }))
assert(R.add(list, { text = "Stretch", on = "pages", every = 3 }))
assert(R.add(list, { text = "Note it", on = "app", arg = "kosFrames" }))
assert(not R.add(list, { text = "x", on = "teatime" }) and not R.add(list, { text = "", on = "resume" }))
assert(#R.feed(list, "resume") == 1 and #R.feed(list, "resume") == 1, "every time")
assert(#R.feed(list, "notcharging") == 1 and #R.feed(list, "notcharging") == 0, "once")
assert(list[2].done and list[2].fired == 1 and list[2].count == 1)
local fired = 0
for _ = 1, 7 do fired = fired + #R.feed(list, "pages") end
assert(fired == 2, "every 3rd page turn: 2 of 7")
assert(#R.feed(list, "app", "kosPhase") == 0 and #R.feed(list, "app", "kosFrames") == 1)
assert(R.describe(list[3]) == "when pages turn (counts each turn), every 3 times")
assert(R.remove(list, 1) and #list == 3 and not R.remove(list, 99))
assert(R.add(list, { text = "y", on = "home" }).id == 5, "ids never reused")
print("event reminders ok")
