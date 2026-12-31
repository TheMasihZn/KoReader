-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- QUI: every command, ids and targets that must be refused, two devices, back (in-memory fs, fake windows)
package.path = "frontend/?.lua;" .. package.path
local S = require("apps/kos/qstate"); local U = require("apps/kos/qui")
local files = {}
local fs = {
    read = function(p, o) return files[p] and files[p]:sub((o or 0) + 1) end,
    append = function(p, s) files[p] = (files[p] or "") .. s end,
    size = function(p) return files[p] and #files[p] end,
    mkdir = function() end,
    list = function(d)
        local o = {}
        for p in pairs(files) do if p:sub(1, #d + 1) == d .. "/" then o[#o + 1] = p:sub(#d + 2) end end
        table.sort(o); return o
    end,
}
local function device(who)
    local d = { win = {}, out = nil }
    d.q = U.new{
        store = S.open(fs, { dir = "/s", instance = who }),
        references = function() return { "# id\ttarget\ttitle\nnotes\tpanel\told\nbad id\tpanel\nx\tapp:a b\nout\tq:../secret\n",
            "notes\tpanel\tNotes\r\nplan\tq:Plans/plan.md\tPlan\n" } end,
        apps = function() return { terminal = "Terminal" } end,
        open = function(id, target, title, place)
            if target == "app:broken" then return nil, "no such app" end
            d.win[id] = target .. "|" .. title .. "|" .. tostring(place); return true
        end,
        close = function(id) d.win[id] = nil end,
        write = function(t) d.out = t; return true end,
    }
    function d.ok(l) local r, why = d.q:run(l); assert(r, tostring(why) .. " <- " .. l); return r end
    function d.no(l) local n = d.q.store.phi; local r, why = d.q:run(l); assert(r == nil and why, "should refuse: " .. l); assert(d.q.store.phi == n, "nothing written: " .. l); return why end
    return d
end
local a = device("fold")

a.ok("QUI panel open notes left"); assert(a.win.notes == "panel|Notes|left", "deeper level of q.reference wins")
a.ok("panel open terminal"); assert(a.win.terminal == "app:terminal|Terminal|nil", "an installed app needs no entry")
a.ok("qui panel open plan"); assert(a.win.plan == "q:Plans/plan.md|Plan|nil")
a.no("panel open nowhere"); a.no("panel open out"); a.no("panel open x"); a.no("panel open notes up"); a.no("panel open")
a.no("panel new a.b panel"); a.no("panel new e q:/etc/passwd"); a.no("panel new e q:a/../../b"); a.no("panel new e sh:ls")
a.no("os.execute('ls')"); a.no("panel explode notes")
a.ok("panel new bad app:broken"); a.no("panel open bad"); assert(not a.q.store:get("panel.bad.open"), "a failed open is not in the state")
assert(a.ok("# comment") == "" and a.ok("  ") == "")

-- delta: the first one switches to adding and the sign becomes −
assert(a.q:sign("notes") == "+")
a.ok("QUI delta notes"); assert(a.q:sign("notes") == "−")
a.ok("delta notes"); assert(a.q:sign("notes") == "+")
a.ok("delta notes + نان بخر"); a.ok("delta notes + two - 2"); a.ok("delta notes + three")
a.ok("delta notes - 2"); assert(table.concat(a.q:lines("notes"), "|") == "نان بخر|three"); a.no("delta notes - 9"); a.no("delta notes what")
a.ok("back"); assert(#a.q:lines("notes") == 3)
a.ok("back"); assert(#a.q:lines("notes") == 2, "back again goes one further")

-- snapshot, change, return: windows follow
assert(a.ok("snapshot before lunch") == "snapshot 0000")
a.ok("panel close notes"); assert(not a.win.notes)
a.ok("delta notes + later")
a.ok("back 0000"); assert(a.win.notes and #a.q:lines("notes") == 2); a.no("back 0007")
assert(a.ok("show notes"):find("1. نان بخر", 1, true))
a.q:windowClosed("plan"); assert(not a.q.store:get("panel.plan.open"))

-- another device: same state, windows only when asked; same q.0__md
local b = device("laptop")
assert(not next(b.win) and #b.q:lines("notes") == 2)
b.ok("resume"); assert(b.win.notes == "panel|Notes|left" and b.win.terminal and not b.win.plan)
b.ok("delta notes + from the laptop")
assert(a.ok("sync"):find("^0 new change") and #a.q:lines("notes") == 3, "every command reads first")
b.ok("sync"); assert(a.out == b.out and a.out:find("from the laptop", 1, true))
a.ok("back"); assert(#a.q:lines("notes") == 3, "back undoes this device's own step only")

-- a script stops at the first line that fails
local rep, ok = a.q:script("delta notes + s1\nnope\ndelta notes + s2")
assert(not ok and rep:find("✗ nope", 1, true) and a.q:lines("notes")[4] == "s1" and not a.q:lines("notes")[5])
print("qui ok")
