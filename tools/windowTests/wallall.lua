-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- Every program, page and control of UniOS on the endless table: does it open there, in what, without an error? (masih, 2026-12-31: everything
-- we built must be within reach there, each in its place and its sandbox.) One line for each: id, how, what is wrong.
dofile(DIR .. "/pre.lua")
local UIManager, Device = require("ui/uimanager"), require("device")
local Windows, Registry, Completeness = require("apps/kos/windows"), require("apps/kos/appregistry"), require("apps/kos/completeness")
G_reader_settings:saveSetting("kos_wall_own", os.getenv("OWN") ~= "0")
Device.hasEinkScreen = function() return false end
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local wall, i, wrong = nil, 0, {}
local logger = require("logger")
local err = logger.err
logger.err = function(...) local t = { ... } for k, v in ipairs(t) do t[k] = tostring(v) end wrong[#wrong + 1] = table.concat(t, " ") return err(...) end
local function step()
    i = i + 1
    local it = wall.items[i]
    if not it then
        for _i, p in ipairs(Completeness.PROGRAMS) do check(p[1] == "wall" or p[1] == "plainlist" --[[ only on Android ]] or wall.of[p[1]], p[1] .. " is not on the table") end
        log(n .. " checks, " .. failed .. " failed")
        return UIManager:quit(0)
    end
    if not it.app then return step() end
    local id, before = it.app.id, #UIManager._window_stack
    if wall.gone then log("the table was closed by the one before") Registry:launch(Registry.app("wall")) wall = require("apps/kos/wall").current before = #UIManager._window_stack end
    wrong = {}
    local ok, p = pcall(wall.show, wall, id)
    local function look()
        local s = ok and type(p) == "table" and wall.live[p.id]
        if s and s.starting then return UIManager:scheduleIn(0.1, look) end
        local how, text = "outside", ""
        if s then
            how = s.own and "sandbox" or "light"
            local w = s.own and s:ask("windows") or s:run(function() local o = {} for _i, w in ipairs(Windows.list) do o[_i] = { title = Windows.displayTitle(w) } end return o end)
            text = w and #w > 0 and w[1].title or "no window"
            if text == "no window" then
                local top = "local t = {} for _i, e in ipairs(require('ui/uimanager')._window_stack) do local w = e.widget t[#t + 1] = tostring(w.name or w.title or w.id or w.text or (w.title_bar and w.title_bar.title) or '?'):sub(1, 40) end return table.concat(t, ' > ')"
                text = "stack " .. tostring(s.own and s:ask("run", top) or s:run(loadstring(top)))
                local bb = s.bb
                if bb then bb:writePNG(OUT .. "/all-" .. id .. ".png") end
            end
            if s.error then wrong[#wrong + 1] = tostring(s.error) end
        else text = "windows " .. #UIManager._window_stack - before end
        if not ok then wrong[#wrong + 1] = tostring(p) end
        log(id, how, "|", text, "|", (table.concat(wrong, " ; "):gsub("%s+", " "):sub(1, 200)))
        check(ok and #wrong == 0 and (not text:find("^stack [^>]*$") or id == "files" or id == "qrclipboard"), id)
        if s then wall:close(p, true) end
        while #UIManager._window_stack > before do UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget) end
        UIManager:scheduleIn(0.05, step)
    end
    UIManager:scheduleIn(0.35, look)
end
Registry:launch(Registry.app("wall"))
UIManager:scheduleIn(1, function() wall = require("apps/kos/wall").current step() end)
