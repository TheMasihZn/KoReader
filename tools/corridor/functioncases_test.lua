-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Runs the examples of the saved functions listed in STEPS (functions/*.function) on the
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

function STEPS.appDrawer()
    local Drawer = require("apps/kos/appdrawer")
    return { plan = function(w, h, empty) return Drawer.plan(w, h, function(v) return v end, empty) or false end }
end

function STEPS.animator()
    local Animator = require("apps/kos/animator")
    return {
        change = function(n, heat, k) return Animator.fire(n, heat)[k] end,
        levels = function(n, heat, k)
            local p = Animator.play(Animator.fire(n, heat))
            for _ = 1, k do p:step() end
            return p:state()
        end,
        pack = function(before, now) return Animator.pack(before, now) end,
    }
end

function STEPS.formulaField()
    local Animator, Field = require("apps/kos/animator"), require("apps/kos/formulafield")
    return {
        frame = function(text, n, heat, k)
            local p = Animator.play(Animator.fire(n, heat, (Field.read(text))))
            for _ = 1, k do p:step() end
            return table.concat(p.level)
        end,
        made = function(text, n, heat)
            local fire = Animator.fire(n, heat, (Field.read(text)))
            return { #fire, fire.jump }
        end,
        wrong = function(text)
            local _f, errors = Field.read(text)
            return errors[1] and { errors[1].line, errors[1].text } or false
        end,
    }
end

function STEPS.letters()
    local Letters = require("apps/kos/letters")
    local function names(doc, set)
        local out = {}
        for i, l in ipairs(doc) do if set[i] then out[#out + 1] = l.name end end
        return out
    end
    return {
        read = function(text) local doc = Letters.read(text) return doc and Letters.write(doc) or false end,
        group = function(text, i, kind) local doc = Letters.read(text) return names(doc, Letters.group(doc, i, kind)) end,
        lasso = function(text, points) local doc = Letters.read(text) return names(doc, Letters.lasso(doc, points)) end,
        stretch = function(text, i, kind, x, y, fx, fy)
            local doc = Letters.read(text)
            Letters.stretch(doc, Letters.group(doc, i, kind), x, y, fx, fy)
            return Letters.write(doc)
        end,
    }
end

function STEPS.entropyFrames()
    local Frames = require("apps/kos/entropyframes")
    local function round(v) return v and math.floor(v * 10000 + 0.5) or false end
    return {
        chain = function(states)
            local chain, out = Frames.chain(states), {}
            for i, f in ipairs(chain) do out[i] = { round(f.H), round(f.dS), round(f.dTheta and math.deg(f.dTheta)) } end
            return { out, round(chain.max), chain.left_out }
        end,
        spread = function(n, steps) return Frames.spread(n, steps) end,
    }
end

function STEPS.fitWindows()
    local Fit = require("apps/kos/ui/fit")
    local function rect(r) return { x = r[1], y = r[2], w = r[3], h = r[4] } end
    local function list(r) return r and { r.x, r.y, r.w, r.h } or false end
    return {
        place = function(area, w, h, opts) return list(Fit.place(rect(area), { w = w > 0 and w or nil, h = h }, opts)) end,
        again = function(area, was, h) return list(Fit.again(rect(area), rect(was), { h = h })) end,
        widths = function(area, gap, max_w) return Fit.widths(rect(area), gap, max_w) end,
    }
end

function STEPS.phoneKeyboard()
    G_reader_settings = G_reader_settings or { isTrue = function() return false end, nilOrTrue = function() return true end }
    package.loaded["ui/uimanager"] = package.loaded["ui/uimanager"] or { scheduleIn = function() end, unschedule = function() end }
    package.loaded["apps/kos/systeminput"] = nil
    local SI = require("apps/kos/systeminput")
    package.loaded["apps/kos/systeminput"] = nil
    SI.bridge = { available = function() return true end, open = function() return false end,
        state = function() return "" end, close = function() end }
    local now, field = 0, { text = "ab" }
    SI.now = function() return now end
    SI.open(field)
    return {
        edit = function(...) return { SI.plan(...) } end,
        word = function(text, cursor) return SI.wordBefore(SI.utf8chars(text), cursor) end,
        resize = function(seconds)
            SI.whileResizing(function() now = now + seconds; SI.leave(field) end)
            return SI.isOpen()
        end,
        leave = function(seconds) now = now + seconds; SI.leave(field); return SI.isOpen() end,
        field = function(text)
            local new = { text = text }
            local taken = SI.adopt(new)
            if taken then field = new end
            return taken
        end,
    }
end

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
        cover = function(...)
            local _, w, h = require("apps/kos/lastframe").cover(...)
            return { w, h }
        end,
        level = function(value, noise) return require("apps/kos/winwall").level(value, noise) end,
        place = function(...)
            local p = Taskbar.plan(...)
            return { p.x, p.shown }
        end,
        parts = function(w, count)
            local l = Taskbar.layout(w, count, 40, { arrow = true, voice = true, battery = true })
            return { l.left, l.tray, l.date, l.status, l.cell }
        end,
        caption = function(room, names)
            local shown, width = Style.captionPlan(room, set(names))
            return { shown, width }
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

function STEPS.statusLine()
    local Line = require("apps/kos/statusline")
    return {
        place = function(...)
            local out = {}
            for i, r in ipairs{ Line.place(...) } do out[i] = { r.x, r.y, r.w, r.h } end
            return out
        end,
        oneLine = Line.oneLine,
        tail = function(text, most) return Line.tail(text, function(t) return select(2, t:gsub("[^\128-\191]", "")) <= most end) end,
        rtl = Line.rtl,
    }
end

function STEPS.focusControls()
    local Focus, Rest = require("apps/kos/ui/focus"), require("apps/kos/restkeyboard")
    local function round(v) return math.floor(v + 0.5) end
    return {
        centres = function(w, h, hand, saved)
            local out = {}
            for i, c in ipairs(Focus.centres({ x = 0, y = 0, w = w, h = h }, hand, saved or nil, 40 * Focus.SIZE)) do out[i] = { round(c.x), round(c.y) } end
            return out
        end,
        slots = function(w, h, x, y, most)
            local out = {}
            for i, s in ipairs(Focus.slots({ x = 0, y = 0, w = w, h = h }, { x = x, y = y }, 40 * Focus.SIZE, 0, most)) do out[i] = { round(s.x), round(s.y), s.ring } end
            return out
        end,
        rank = Focus.rank,
        wanted = Rest.decide,
    }
end

function STEPS.homePage()
    local Home, Grid = require("apps/kos/windesktop"), require("apps/kos/programgrid")
    return {
        groups = function(list, pins)
            local apps = {}
            for i, id in ipairs(list) do apps[i] = { id = id:gsub("^own:", ""), tap_only = id:find("^own:") ~= nil } end
            local out = {}
            for i, g in ipairs(Grid.groups(apps, pins)) do
                out[i] = { g.title }
                for _, a in ipairs(g.apps) do table.insert(out[i], a.id) end
            end
            return out
        end,
        pages = function(counts, w, h, cell_w, cell_h, head, gap)
            local groups = {}
            for i, n in ipairs(counts) do groups[i] = { apps = {} } for j = 1, n do groups[i].apps[j] = j end end
            local pages, cols = Grid.pages(groups, w, h, { cell_w = cell_w, cell_h = cell_h, head = head, gap = gap })
            local out = {}
            for i, page in ipairs(pages) do
                out[i] = {}
                for j, part in ipairs(page) do out[i][j] = { part.group, part.y, part.first, part.last } end
            end
            return { cols, out }
        end,
        plan = function(w, h, windows, q, hand)
            local plan, out = Home.plan(w, h, windows, q, hand), {}
            for i, r in ipairs{ plan.windows or false, plan.programs, plan.controls, unpack(plan.search) } do out[i] = r and { r.x, r.y, r.w, r.h } end
            return out
        end,
        cards = function(...) return { Home.cards(...) } end,
    }
end

function STEPS.uiControls()
    local Values = require("apps/kos/ui/values")
    return setmetatable({ toHsv = function(hex) return { Values.toHsv(hex) } end }, { __index = Values })
end

function STEPS.motionRules()
    local Motion, steps = require("apps/kos/ui/motion"), {}
    for _, name in ipairs{ "ease", "push", "bump", "cross", "rubber", "size" } do
        steps[name] = function(...) return math.floor(Motion[name](...) * 1e6 + 0.5) / 1e6 end
    end
    return steps
end

function STEPS.uniosTheme()
    return { at = function(...)
        local c = require("apps/kos/ui/sky").at(...)
        for i = 1, 3 do c[i] = math.floor(c[i] + 0.5) end
        return c
    end }
end

function STEPS.seekBar()
    -- only its pure half is asked, so KOReader's parts are stand-ins while it loads
    local stub, was = setmetatable({}, { __index = function() return function() return {} end end }), {}
    local parts = { device = { screen = stub }, ["ui/widget/container/inputcontainer"] = { extend = function(_, o) return o end } }
    for _, name in ipairs{ "ffi/blitbuffer", "ui/font", "ui/geometry", "ui/gesturerange", "ui/widget/textwidget", "ui/uimanager" } do parts[name] = stub end
    for name, part in pairs(parts) do was[name], package.loaded[name] = package.loaded[name] or false, part end
    local SeekBar = require("apps/kos/ui/seekbar")
    package.loaded["apps/kos/ui/seekbar"] = nil
    for name in pairs(parts) do package.loaded[name] = was[name] or nil end
    return { pageAt = SeekBar.pageAt, mark = function(...) return { SeekBar.mark(...) } end }
end

function STEPS.pictureRate()
    local was = package.loaded["ui/time"]
    package.loaded["ui/time"] = was or {} -- only the clock needs it
    local Pictures = require("apps/kos/ui/pictures")
    package.loaded["ui/time"], package.loaded["apps/kos/ui/pictures"] = was, nil
    local function near(x) return tonumber(("%.6f"):format(x)) end
    return { rate = Pictures.rate, mean = function(...) return near(Pictures.mean(...)) end,
        due = function(...) local n, open = Pictures.due(...) return { n, near(open) } end }
end

function STEPS.timeBar()
    local stub, was = setmetatable({}, { __index = function() return function() return {} end end }), {}
    local parts = { device = { screen = stub }, ["ui/widget/container/inputcontainer"] = { extend = function(_, o) return o end } }
    for _, name in ipairs{ "ffi/blitbuffer", "ui/font", "ui/geometry", "ui/widget/textwidget", "ui/uimanager" } do parts[name] = stub end
    for name, part in pairs(parts) do was[name], package.loaded[name] = package.loaded[name] or false, part end
    local TimeBar = require("apps/kos/ui/timebar")
    package.loaded["apps/kos/ui/timebar"] = nil
    for name in pairs(parts) do package.loaded[name] = was[name] or nil end
    local function room(r) return { x = r[1], y = r[2], w = r[3], h = r[4] } end
    return { move = TimeBar.move, stroke = TimeBar.stroke, short = TimeBar.short, thumb = function(...) return { TimeBar.thumb(...) } end, placeAt = function(r, ...) return TimeBar.placeAt(room(r), ...) end,
        rect = function(r, ...) local b = TimeBar.rect(room(r), ...) return { b.x, b.y, b.w, b.h } end }
end

function STEPS.fromTheEnd()
    local Place = require("apps/kos/ui/place")
    return { at = Place.at, solve = function(height, rows, gap, bar)
        local list = {}
        for i, r in ipairs(rows) do list[i] = { r[1], tonumber(r[2]), rest = r[3] } end
        local pages, at = Place.solve(height, list, gap, bar)
        return { pages, at or false }
    end }
end

function STEPS.iconMeanings()
    local M = require("apps/kos/iconmeanings")
    return {
        fields = M.fields, values = M.values, word = M.word,
        code = function(from, step)
            local v = {}
            for i = 1, 51 do v[i] = from + (i - 1) * step end
            v = M.unpack(M.pack(v))
            for i = 1, 51 do v[i] = math.floor(v[i] * 127 + 0.5) end
            return v
        end,
        nearest = function(rows, vector)
            local list = {}
            for i, r in ipairs(rows) do list[i] = { icon = r[1], vector = r[2] } end
            return M.nearest(list, vector).icon
        end,
    }
end

function STEPS.iconFont()
    local F = require("apps/kos/iconfont")
    return {
        name = F.nameOf,
        bytes = function(code) return { F.utf8(code):byte(1, -1) } end,
        assign = function(csv, names) local text, new = F.assign(csv, names, F.FIRST) return { text, new } end,
        rings = function(rows) -- one character for a pixel, # is ink
            local ink, w = {}, #rows[1]
            for y, row in ipairs(rows) do for x = 1, w do ink[(y - 1) * w + x - 1] = row:sub(x, x) == "#" and 1 or 0 end end
            return #F.glyph(ink, w, #rows)
        end,
    }
end

function STEPS.characterSet()
    local C = require("apps/kos/characters")
    return {
        plain = C.plain,
        find = function(csv, query, group) local out, list = {}, C.parse(csv, "en") for i, k in ipairs(C.search(list, query, group)) do out[i] = list[k].char end return out end,
        rings = function(contours) return C.rings(contours) end,
    }
end

function STEPS.sharedIcons()
    local S = require("apps/kos/iconshare")
    return {
        claim = function(name, taken) local set = {} for _, c in ipairs(taken) do set[c] = true end return S.claim(name, set) end,
        merge = function(journals)
            local out = {}
            for name, o in pairs(S.merge(journals)) do out[#out + 1] = { name, o.svg, o.code } end
            table.sort(out, function(a, b) return a[1] < b[1] end)
            return out
        end,
    }
end

function STEPS.themeColors()
    local T = require("apps/kos/theme")
    return {
        solve = function(background, primary, secondary, tertiary)
            local c = T.solve{ background = background, primary = primary, secondary = secondary, tertiary = tertiary }
            return { c.dark, T.hex(c.top), T.hex(c.middle), T.hex(c.primary), T.hex(c.secondary), T.hex(c.tertiary) }
        end,
        paint = function(hex, middle, dark) return T.hex(T.paint(T.rgb(hex), T.rgb(middle), dark)) end,
        seen = function(hex, middle, dark) return T.hex(T.seen(T.rgb(hex), T.rgb(middle), dark)) end,
    }
end

function STEPS.colorPicker()
    local V = require("apps/kos/ui/values")
    return { toHsv = function(hex) return { V.toHsv(hex) } end, toHex = V.toHex, read = function(text) return V.read({ type = "color" }, text) end }
end

function STEPS.quantum()
    local Q = require("apps/kos/ui/quantum")
    return { per = Q.per, steps = Q.steps, dp = Q.dp, whole = Q.whole, fit = function(...) return { Q.fit(...) } end,
        square = function(...) return { Q.square(...) } end, edges = Q.edges }
end

function STEPS.oneGrid()
    local G, M = require("apps/kos/ui/grid"), require("apps/kos/ui/mass")
    return { near = G.near, down = G.down, up = G.up, row = function(...) return { G.row(...) } end, dots = G.dots, apart = G.apart, move = function(...) return { M.move(...) } end }
end

function STEPS.bendKeys()
    local B = require("apps/kos/bendkeys")
    local function rects(list) local out = {} for i, k in ipairs(list) do out[i] = { x = k[1], y = k[2], w = k[3], h = k[4] } end return out end
    return {
        dots = function(keys) return B.dots(rects(keys)) end,
        lens = function(keys, w, h, from, to)
            local space = require("apps/kos/ui/manifold").space({ x = 0, y = 0, w = w, h = h })
            keys = rects(keys)
            local new, places, large = space:lens(from, to), {}, {}
            for i, p in ipairs(B.points(keys)) do local x, y = space:toScreen(p[1], p[2]) places[i] = { x, y } end
            for i, k in ipairs(keys) do large[i] = space:enlarged(new, k.x + k.w / 2, k.y + k.h / 2) end
            local out = {}
            for i, r in ipairs(B.place(keys, places, { x = 0, y = 0, w = w, h = h }, large)) do out[i] = { r.x, r.y, r.w, r.h } end
            return out
        end,
    }
end

function STEPS.infoSpace()
    local I = require("apps/kos/infospace")
    local function round(x) return math.floor(x * 1000 + 0.5) end
    return {
        told = function(d, i) return round(I.told(d, i, 1.5)) end,
        compare = function(icon, word, i, ki, kw) local r = I.compare(icon, word, i, ki, kw, 1.5) return { round(r.icon), round(r.word), round(r.both) } end,
        guessed = function(start, text, list) return round(I.guessed(start, text, list)) end,
        best = function(ways) return (I.best(ways)) end,
    }
end

function STEPS.nBody()
    return { run = function(name, till)
        local s = require("apps/kos/nbody").start(name)
        while s.t < till - 1e-12 do s:advance(math.min(0.05, till - s.t)) end
        local out = { s.x[1], s.y[1], s.x[2], s.y[2] }
        for i = 1, 4 do out[i] = math.floor(out[i] * 1000 + 0.5) end
        return out
    end }
end

function STEPS.diceForecast()
    local Dice = require("apps/kos/dice")
    local function round(x) return math.floor(x * 10 + 0.5) end
    return {
        window = function(rolls, N)
            local w = Dice.new{ die = "own", rolls = rolls }:window(N)
            return { w.count, round(w.chi2), math.floor(w.p * 1000 + 0.5) }
        end,
        forecast = function(rolls)
            local p, best, odd = Dice.new{ die = "own", rolls = rolls }:forecast()
            for i = 1, 6 do p[i] = round(100 * p[i]) end
            return { p, best, round(100 * odd) }
        end,
    }
end

function STEPS.energyAccount()
    local Energy = require("apps/kos/energy")
    local function round(x, by) return math.floor(x * by + 0.5) end
    return {
        charge = function(o, minutes)
            local e = Energy.new(o)
            for _ = 1, minutes do e:advance(60) end
            local a = e:account()
            return { round(a.wall / 3600, 100), round(a.stored / 3600, 100), round(a.lost / 3600, 100), round(a.work / 3600, 100), round(a.waiting / 3600, 100), round(a.loss, 1000), round(a.by_time, 1000) }
        end,
        sum = function(jobs, price) local s = Energy.sum(jobs, price) return { round(s.joules, 1), round(s.measured, 1), s.unknown, round(100 * s.euros, 1000) } end,
        left = function(parts) return round(Energy.left(parts), 10000) end,
    }
end

function STEPS.qFolder()
    return {
        root = function(folders, koreader, storage, chosen)
            local there = {}
            for _, f in ipairs(folders) do there[f] = "directory" end
            return (require("apps/kos/qfractal").resolveRoot({ kind = function(p) return there[p] end },
                { setting = chosen, kodir = koreader, home = storage }))
        end,
    }
end

function STEPS.answerStream()
    package.loaded.json = package.loaded.json or { decode = function(text) -- enough for the examples
        local c = text:match('"content":"(.-)"')
        return c and { choices = { { delta = { content = c }, message = { content = c } } } } or error("json")
    end }
    package.loaded.gettext = package.loaded.gettext or function(text) return text end
    package.loaded["ffi/util"] = package.loaded["ffi/util"] or { template = function(text) return text end }
    return {
        words = function(pieces)
            local so, out = {}, {}
            for i, piece in ipairs(pieces) do out[i] = require("apps/kos/localmodel").words(so, piece) end
            return { out, so.over or false }
        end,
        whole = function(raw) return require("apps/kos/localmodel").whole(raw) or false end,
    }
end

function STEPS.loadingPlaceholder()
    return {
        edge = function(rows, r) -- "." ground, "#" letter
            local ffi, h, w = require("ffi"), #rows, #rows[1]
            local ink, out = ffi.new("uint8_t[?]", w * h), {}
            for y = 1, h do for x = 1, w do ink[(y - 1) * w + x - 1] = rows[y]:sub(x, x) == "#" and 255 or 0 end end
            local e = require("apps/kos/ui/loading").edge(ink, w, h, r)
            for i = 0, w * h - 1 do out[i + 1] = e[i] end
            return out
        end,
        heat = function(frame, x, y)
            local map, side = require("apps/kos/ui/loading").map(frame)
            return map[y * side + x]
        end,
        says = function(text) return require("apps/kos/ui/loading").says(text) end,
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

function STEPS.qShare()
    local S = require("apps/kos/qshare")
    return {
        name = function(name, there) return S.freeName(name, function(n) return set(there)[n] or false end) end,
        -- files: { path = content }; folders are where files are. secret: what is never shared
        plan = function(files, path, secret)
            local fs = {}
            function fs.kind(p)
                if files[p] then return "file" end
                for f in pairs(files) do if f:sub(1, #p + 1) == p .. "/" then return "directory" end end
            end
            function fs.list(dir)
                local names, out = {}, {}
                for f in pairs(files) do
                    local n = f:sub(1, #dir + 1) == dir .. "/" and f:sub(#dir + 2):match("^[^/]+")
                    if n and not names[n] then names[n] = true out[#out + 1] = n end
                end
                table.sort(out)
                return out
            end
            function fs.same(a, b) return files[a] == files[b] end
            local r = S.plan(fs, "/s/Q", path, function(p) return set(secret)[p:match("[^/]*$")] or false end)
            return { r.state, r.name or r.rel or r.why, r.files or {}, r.skipped or 0 }
        end,
        where = function(lists, rel, own)
            local all = {}
            for id, list in pairs(lists) do
                all[id] = {}
                for path, sum in pairs(list) do all[id][path] = { md5 = sum } end
            end
            return { S.where(all, rel, own) }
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

function STEPS.lookInside()
    local P = require("apps/kos/packages")
    return {
        parts = function(text, kind, ext)
            local out = P.parts(text, kind, ext)
            for i, p in ipairs(out or {}) do out[i] = { p.path, p.text } end
            return out or false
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

local function rect(r) return { x = r[1], y = r[2], w = r[3], h = r[4] } end
local function rects(list) local o = {}; for i, r in ipairs(list or {}) do o[i] = rect(r) end; return o end

function STEPS.keyboardBlur()
    local KeyBlur = require("apps/kos/keyblur")
    return {
        number = function(text) return KeyBlur.number(text) or false end,
        sigma = function(n, dp) return math.floor(KeyBlur.sigma(n, dp) * 1000 + 0.5) / 1000 end,
        holes = function(box, cells)
            local out = {}
            for i, h in ipairs(KeyBlur.holes(box, cells)) do out[i] = { h.x, h.y, h.w, h.h } end
            return out
        end,
    }
end

function STEPS.keyboardLens()
    local Lens = require("apps/kos/lens")
    local map
    local function about(m) map = m; return m and { m.kind, m.bounds.x, m.bounds.y, m.bounds.w, m.bounds.h } or false end
    local function spot(x, y) return x and thousandths({ x, y }) or false end
    return {
        gap = function(band, covered) return about(Lens.gap(rect(band), Lens.freeRows(rect(band), rects(covered)))) end,
        bridge = function(band, mouth, room) return about(Lens.bridge(rect(band), rect(mouth), room)) end,
        strip = function(band, mouth, n, mode) return about(Lens.strip(rect(band), rect(mouth), n, mode)) end,
        rows = function(shapes, screen)
            local list = {}
            for i, k in ipairs(shapes) do list[i] = rect(k) end
            return about(Lens.rows(list, rect(screen)))
        end,
        pair = function(a, b, screen, reach) return about(Lens.pair(rect(a), rect(b), rect(screen), reach)) end,
        pace = function(x, y, dx, dy) return thousandths({ Lens.pace(map, x, y, dx, dy) })[1] end,
        glide = function(p, v, to, dt) return thousandths({ Lens.glide(p, v, to, dt) }) end,
        hole = function(shape, screen, reach, keep)
            return about(Lens.hole(rect(shape), Lens.reachRect(rect(shape), rect(screen), reach, rects(keep))))
        end,
        toScreen = function(x, y) return spot(map:toScreen(x, y)) end,
        toSource = function(x, y) return spot(map:toSource(x, y)) end,
        scale = function(x, y) return thousandths({ map:scaleAt(x, y) }) end,
        cells = function(fine)
            local out = {}
            for i, c in ipairs(Lens.cells(map, fine) or {}) do
                out[i] = thousandths({ c.d.x, c.d.y, c.d.w, c.d.h, c.s.x, c.s.y, c.s.w, c.s.h })
            end
            return #out > 0 and out
        end,
    }
end

function STEPS.flowAround()
    local F = require("apps/kos/flowaround")
    return {
        pieces = function(x0, x1, y0, y1, shapes, min_w) return F.pieces(x0, x1, y0, y1, rects(shapes), min_w) end,
        text = function(area, line_h, shapes, words, space, min_w, rtl)
            local placed, rest = F.text(rect(area), line_h, rects(shapes), words, { space = space, min_w = min_w, rtl = rtl })
            return { placed, rest or 0 }
        end,
        grid = function(area, w, h, shapes, n) return F.grid(rect(area), w, h, rects(shapes), n) end,
    }
end

function STEPS.bendSpace()
    local M = require("apps/kos/ui/manifold")
    return { pull = function(w, h, reach, from, to, places)
        local map, out = M.space({ x = 0, y = 0, w = w, h = h }), {}
        map:pull(from, to, reach)
        for i, p in ipairs(places) do
            local x, y = map:toScreen(p[1], p[2])
            out[i] = { math.floor(100 * x + 0.5), math.floor(100 * y + 0.5) }
        end
        return out
    end }
end

function STEPS.softGrid()
    local M = require("apps/kos/ui/manifold")
    local function k(x) return math.floor(x * 1000 + 0.5) end
    local function rect(r) return { x = r[1], y = r[2], w = r[3], h = r[4] } end
    local function all(list)
        local out = {}
        for i, r in ipairs(list) do out[i] = #r == 3 and { cx = r[1], cy = r[2], r = r[3] } or rect(r) end
        return out
    end
    local function pair(x, y) return { k(x), k(y) } end
    return {
        source = function(shapes, screen, x, y) return pair(M.soft(all(shapes), rect(screen)):toSource(x, y)) end,
        screen = function(shapes, screen, u, v) return pair(M.soft(all(shapes), rect(screen)):toScreen(u, v)) end,
        arc = function(points)
            local a = M.arc(points)
            return a and { k(a.cx), k(a.cy), k(a.r), k(a.from), k(a.to) } or false
        end,
        along = function(a, step, n)
            local out = M.along({ cx = a[1], cy = a[2], r = a[3], from = a[4], to = a[5] }, step, n)
            for i, p in ipairs(out) do out[i] = pair(p[1], p[2]) end
            return out
        end,
        expand = function(shapes, screen, t)
            local out = M.expand(all(shapes), rect(screen), t)
            for i, r in ipairs(out) do out[i] = { k(r.x), k(r.y), k(r.w), k(r.h) } end
            return out
        end,
        plane = function(screen, cx, cy, ox, oy, px, py, u, v) return pair(M.plane(rect(screen), cx, cy, ox, oy, px, py):toScreen(u, v)) end,
        planeBack = function(screen, cx, cy, ox, oy, px, py, x, y) return pair(M.plane(rect(screen), cx, cy, ox, oy, px, py):toSource(x, y)) end,
        scale = function(shapes, screen, u, v, size) return k(M.scale(M.soft(all(shapes), rect(screen)), u, v, size)) end,
        key = function(shapes, screen, i, q, ...)
            local list = all(shapes)
            local at, edge = M.fill(M.soft(list, rect(screen)), list[i], q)
            local x, y, s = M.key(at, edge, ...)
            return { k(x), k(y), k(s) }
        end,
        room = function(shapes, screen, i, q, s, t)
            local list = all(shapes)
            return pair(M.fill(M.soft(list, rect(screen)), list[i], q)(s, t))
        end,
    }
end

function STEPS.framalGrid()
    local M = require("apps/kos/ui/manifold")
    local function k(v) return v and math.floor(v * 1000 + 0.5) or false end
    local function map(m) return M.source(unpack(m)) end
    local function pair(x, y) return x and { k(x), k(y) } or false end
    return {
        at = function(m, x, y)
            local a = M.at(m and map(m) or nil, x, y)
            return { k(a.N), k(a.bits), k(a.leak) }
        end,
        toSource = function(m, x, y) return pair(map(m):toSource(x, y)) end,
        toScreen = function(m, u, v) return pair(map(m):toScreen(u, v)) end,
        besideSource = function(shapes, screen, room, x, y) return pair(M.beside(rects(shapes), rect(screen), room):toSource(x, y)) end,
        besideScreen = function(shapes, screen, room, u, v) return pair(M.beside(rects(shapes), rect(screen), room):toScreen(u, v)) end,
        gatherSource = function(shapes, screen, x, y) return pair(M.gather(rects(shapes), rect(screen)):toSource(x, y)) end,
        gatherScreen = function(shapes, screen, u, v) return pair(M.gather(rects(shapes), rect(screen)):toScreen(u, v)) end,
        coreSource = function(cx, cy, R, m, core, x, y) return pair(M.core(cx, cy, R, m, core):toSource(x, y)) end,
        coreScreen = function(cx, cy, R, m, core, u, v) return pair(M.core(cx, cy, R, m, core):toScreen(u, v)) end,
        centre = function(rows)
            local x, y, mass = M.centre(#rows[1], #rows, function(i, j) return rows[j + 1][i + 1] end)
            return x and { k(x), k(y), k(mass) } or false
        end,
        ring = function(r, period)
            local d = M.dashes(M.circle(0, 0, r), 0, 2 * math.pi * r, period)
            return { #d, k(math.sqrt((d[1][3] - d[1][1]) ^ 2 + (d[1][4] - d[1][2]) ^ 2)) }
        end,
        shared = function(places, q, least)
            local out = M.shared(places, q, least)
            return { out.u, out.v }
        end,
    }
end

function STEPS.overlapRule()
    local O = require("apps/kos/overlap")
    return {
        solve = function(items, area, maybe_covered)
            local list = {}
            for i, it in ipairs(items) do
                list[i] = rect{ it[3], it[4], it[5], it[6] }
                list[i].id, list[i].priority, list[i].min_w, list[i].min_h = it[1], it[2], it[7], it[8]
            end
            local placed, left_out = O.solve(list, rect(area), rects(maybe_covered))
            local out = {}
            for i, p in ipairs(placed) do out[i] = { p.id, p.x, p.y, p.w, p.h } end
            return { out, left_out }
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
