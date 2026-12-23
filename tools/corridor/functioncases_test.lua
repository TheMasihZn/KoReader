--[[--
Runs the examples of the saved functions windowsLook, fileExplorer, claudePrograms and others (functions/*.function) on the
code they were written from. Run by tools/corridor/test.lua, or alone from the repository root:
    luajit tools/corridor/functioncases_test.lua            compare
    luajit tools/corridor/functioncases_test.lua --print windowsLook     print the answers, for new examples
]]
package.path = "frontend/?.lua;" .. package.path
local JSON = require("apps/kos/qstate")

local function set(list)
    local out = {}
    for _, v in ipairs(list) do out[v] = true end
    return out
end
local function ids(list)
    local out = {}
    for i, id in ipairs(list) do out[i] = { id = id } end
    return out
end

--- Each function gives a table of steps; it is made anew for every line, so a line starts from nothing.
local STEPS = {}

function STEPS.windowsLook()
    local Style, Taskbar = require("apps/kos/winstyle"), require("apps/kos/wintaskbar")
    return {
        toggle = function(saved, id)
            local store = { list = saved }
            Style.togglePin("list", id, {
                readSetting = function() return store.list end,
                saveSetting = function(_, _k, v) store.list = v end,
            })
            return store.list
        end,
        bar = function(pinned, windows, n)
            local open = {}
            for i, id in ipairs(windows) do open[i] = { kos_app = id ~= "" and { id = id } or nil } end
            local out = {}
            for i, e in ipairs(Taskbar.fit(Taskbar.entries(ids(pinned), open, {}), n)) do
                out[i] = { e.id or "", #e.windows, e.pinned }
            end
            return out
        end,
        place = function(...)
            local p = Taskbar.plan(...)
            return { p.x, p.shown }
        end,
        parts = function(w, count, twelve)
            local l = Taskbar.layout(w, count, function(n) return n end, { arrow = true, voice = true, battery = true, twelve = twelve })
            return { l.left, l.tray, l.date, l.status, l.tasks, l.search, l.cell }
        end,
        caption = function(room, names)
            local shown, width = Style.captionPlan(room, set(names))
            return { shown, width }
        end,
        icon = function(...)
            local x, y = require("apps/kos/windesktop").place(...)
            return x and { x, y } or false
        end,
        start = function(...)
            local g = require("apps/kos/winstart").grid(...)
            return { g.cols, g.rows, g.pages }
        end,
        hit = function(areas, x, y)
            local hits = {}
            for i, a in ipairs(areas) do hits[i] = { x = a[1], y = a[2], w = a[3], h = a[4], n = i } end
            local h = Style.hitAt(hits, x, y)
            return h and h.n or 0
        end,
        wallpaper = function(u, v, dark) return { Style.wallpaperAt(u, v, dark) } end,
    }
end

function STEPS.uiControls() return require("apps/kos/ui/values") end

function STEPS.loadingPlaceholder()
    return {
        bubble = function(...)
            local x, y, r = require("apps/kos/ui/loading").bubble(...)
            return { math.floor(x + 0.5), math.floor(y + 0.5), math.floor(r + 0.5) }
        end,
    }
end

function STEPS.fileExplorer()
    local X, WinList = require("apps/kos/winexplorer"), require("apps/kos/winlist")
    local nav = { back = {}, fwd = {} }
    return {
        visit = function(path) X.visit(nav, path) return { #nav.back, #nav.fwd } end,
        back = function() return X.step(nav, "back") or false end,
        forward = function() return X.step(nav, "fwd") or false end,
        kind = function(name) return { X.kind(name) } end,
        pane = X.paneWidth,
        short = X.isShort,
        columns = function(w)
            local c = X.columns(w)
            return { c.date, c.type, c.size }
        end,
        first = X.firstSegment,
        row = function(path, is_file, name)
            if is_file == "" then is_file = nil else is_file = is_file == "yes" end
            return WinList.kind{ path = path ~= "" and path or nil, is_file = is_file, name = name ~= "" and name or nil } or false
        end,
        list = WinList.appId,
        date = function(y1, m1, d1, h1, y2, m2, d2, h2)
            return WinList.dateForm(os.time{ year = y1, month = m1, day = d1, hour = h1 },
                os.time{ year = y2, month = m2, day = d2, hour = h2 })
        end,
    }
end

function STEPS.chooseFile()
    local C = require("apps/kos/choosefile")
    local function some(list) return #list > 0 and list or nil end
    return {
        matches = function(name, ext) return C.matches(name, some(ext)) end,
        saveName = function(name, ext) return C.saveName(name, some(ext)) or false end,
        tap = function(mode, multiple, picked, path) return { C.tap({ mode = mode, multiple = multiple }, picked, path) } end,
        result = function(mode, folder, picked, name, ext)
            return C.result({ mode = mode, extensions = some(ext) }, folder, picked, name) or false
        end,
    }
end

function STEPS.claudePrograms()
    local P = require("apps/kos/claudeprograms")
    return {
        parse = P.parse,
        arrive = function(programs, pins, seen)
            local apps = ids(programs)
            for _, a in ipairs(apps) do a.tap_only = true end
            local new_pins, new_seen = P.newPins(apps, pins, seen)
            return new_pins and { new_pins, new_seen } or false
        end,
    }
end

function STEPS.openFile()
    local F = require("apps/kos/filetypes")
    return {
        find = function(user, shipped, path, declared)
            local t, ext = F.lookup(F.merge(F.parse(user), F.parse(shipped)), path, declared ~= "" and declared or nil)
            return t and { t.type, t.title, table.concat(t.open, " "), t.like, ext or "" } or false
        end,
        always = function(user, ext, way, open)
            return F.withDefault(user, ext, way, { type = "t", title = "T", like = "", about = "", open = open })
        end,
    }
end

local function thousandths(v)
    local out = {}
    for i, x in ipairs(v or {}) do out[i] = math.floor(x * 1000 + 0.5) end
    return out
end

function STEPS.liveState()
    local S = require("apps/kos/livestate")
    local L = S.new()
    local function frame(f)
        local names = function(words) local o = {}; for i, w in ipairs(words) do o[i] = w.w end; return o end
        return { phi = f.phi, kind = f.kind, at = f.at, old = names(f.old), new = names(f.new), say = f.say, of = f.of,
            note = f.note, run = f.run, verdict = f.verdict }
    end
    return {
        hear = function(say) local o = {}; for i, f in ipairs(L:hear(say)) do o[i] = frame(f) end; return o end,
        undo = function() return frame(L:undo("")) end,
        snapshot = function(verdict) return frame(L:snapshot(verdict)) end,
        seek = function(phi) L:seek(phi); return L:text() end,
        text = function() return L:text() end,
        tokens = function(say) local o = {}; for i, w in ipairs(S.tokens(say)) do o[i] = { w.w, w.n } end; return o end,
        spelling = function(word) return S.embed(word) end,
        sum = function() return { unpack(L.sum) } end,
        point = function() return thousandths(S.to3(L.sum)) end,
        qubit = function()
            local b, r, s = S.bloch(L.sum)
            return b and thousandths({ b[1], b[2], b[3], r, s }) or {}
        end,
    }
end

local function lines(name, part)
    local out = {}
    for line in assert(io.open(("functions/%s.function/%s.%s"):format(name, name, part))):lines() do out[#out + 1] = line end
    return out
end

local function answers(name, line)
    local steps, out = STEPS[name](), {}
    for i, step in ipairs(assert(JSON.decode(line))) do out[i] = steps[step[1]](unpack(step, 2)) end
    return JSON.encode(out)
end

local function run(check)
    for name in pairs(STEPS) do
        local want = lines(name, "output")
        local cases = lines(name, "input")
        check(#cases > 0 and #cases == #want, name .. ": one answer for each example")
        for i, line in ipairs(cases) do
            local got = answers(name, line)
            check(got == JSON.encode(assert(JSON.decode(want[i]))), ("%s, example %d: got %s"):format(name, i, got))
        end
    end
end

if arg and arg[0] and arg[0]:find("functioncases_test", 1, true) then
    if arg[1] == "--print" then
        for _, line in ipairs(lines(arg[2], "input")) do print(answers(arg[2], line)) end
        os.exit(0)
    end
    local bad, n = 0, 0
    run(function(ok, msg) n = n + 1; if not ok then bad = bad + 1; print("FAIL: " .. msg) end end)
    print(("%d checks, %d failed"):format(n, bad))
    os.exit(bad == 0 and 0 or 1)
end
return run
