-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Modules: what UniOS is made of, from the files in the phone's module folder (apps/kos/modules.lua), and the new pieces that wait
in Q on Google Drive (apps/kos/pieces.lua): a tap starts, pauses or tries again, holding shows more.
]]
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local Modules = require("apps/kos/modules")
local Pieces = require("apps/kos/pieces")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

local App = WidgetContainer:extend{ name = "modules", is_doc_only = false }

local STATES = {
    base = _("in use"), newbase = _("not installed yet"), used = _("in use"), new = _("from the next start"), old = _("kept, older"),
    bad = _("left out"), data = _("in use"), missing = _("missing"),
    app = _("installed"), appnew = _("can be installed"), appoff = _("not installed"), apprun = _("is being installed"), appbad = _("not installed, see why"),
}
local PIECE = { offer = _("Download"), wait = _("waits"), pause = _("paused"), fail = _("Try again"), held = _("waits for another piece"), skip = _("skipped"),
    needbase = _("needs a newer UniOS"), done = _("ready") }
local WHY = { network = _("The connection broke off."), tls = _("The connection is not secure."), certificates = _("This device has no certificates to check the connection with."),
    signin = _("Google asks you to connect again."), full = _("No space, or the folder can't be written."), changed = _("The file was damaged on the way and is fetched again from its beginning."),
    refused = _("You did not allow it."), time = _("No answer came from the browser."), device = _("This works only in the Android app.") }
-- what needs masih first
local ORDER = { missing = 1, newbase = 2, appbad = 3, bad = 3, apprun = 3, appnew = 3, new = 4, base = 5, used = 6, app = 6, data = 7, appoff = 7, old = 8 }

local function why(w) return WHY[w] or type(w) == "number" and T(_("Google answered with error %1."), w) or tostring(w or "") end

local function amount(n)
    return n >= 1e8 and ("%d MB"):format(n / 1e6 + 0.5) or n >= 1e6 and ("%.1f MB"):format(n / 1e6) or ("%d KB"):format(math.ceil(n / 1e3))
end

function App:init()
    self.ui.menu:registerToMainMenu(self)
    Pieces.watch()
    UIManager:scheduleIn(3, function() self:welcome() end)
end

local home = function() return require("device").home_dir or "/sdcard" end
local function key() return require("apps/kos/drive").key{ Modules.folder() or home(), home() .. "/Download", home() } end

local welcomed
--- UniOS begins with a Google account or as a guest. Asked at the start until one of the two is chosen.
function App:welcome()
    local Drive = require("apps/kos/drive")
    if welcomed or Drive.account() or Drive.guest() or not Modules.folder() or not key() then return end
    welcomed = true
    UIManager:show(ConfirmBox:new{
        text = _("Sign in with Google, and all your devices get the same programs, updates and settings by themselves.\n\nAs a guest, nothing is synced. You can sign in later in the program Modules."),
        ok_text = _("Sign in with Google"), cancel_text = _("Stay a guest"), dismissable = false,
        ok_callback = function() self:connect() end, cancel_callback = function() G_reader_settings:makeTrue(Drive.GUEST) end,
    })
end

function App:addToMainMenu(menu_items)
    menu_items.modules = { text = _("Modules"), sorting_hint = "tools", callback = function() self:launchApp() end }
end

local function headline(list)
    if #list == 0 then return _("Modules exist only in the Android app.") end
    local run, have, size, failed = 0, 0, 0, nil
    for _i, p in ipairs(Pieces.rows()) do
        if p.state == "run" or p.state == "wait" then run, have, size = run + 1, have + p.have, size + p.size
        elseif p.state == "fail" then failed = p end
    end
    if run > 0 then return run == 1 and T(_("%1 of %2 for 1 piece"), amount(have), amount(size)) or T(_("%1 of %2 for %3 pieces"), amount(have), amount(size), run) end
    if failed then return failed.title .. ": " .. why(failed.why) end
    local looked = Pieces.looked()
    if looked and looked.why and looked.why ~= "busy" and Pieces.connected() then return why(looked.why) end
    local s = Modules.summary(list)
    if #s.missing > 0 then return T(_("Put into the folder UniOS: %1"), table.concat(s.missing, ", ")) end
    if s.base then return T(_("UniOS %1 is in the folder and not installed yet."), s.base.version) end
    if s.new > 0 then return _("New modules are there. Close UniOS and open it again to use them.") end
    if s.bad > 0 then return _("A module was left out, the version before it is used. Tap it to see why.") end
    return _("Everything is there.")
end

local function items(list)
    local place = {}
    for i, m in ipairs(list) do place[m] = i end
    table.sort(list, function(a, b)
        local x, y = ORDER[a.state] or 9, ORDER[b.state] or 9
        if x ~= y then return x < y end
        return place[a] < place[b]
    end)
    local out = {}
    for _i, m in ipairs(list) do
        out[#out + 1] = { text = m.title .. "  " .. m.version, mandatory = STATES[m.state] or m.state, dim = m.state == "old" or nil, callback = function()
            if (m.state == "appnew" or m.state == "appoff") and Modules.install(m.detail) then return end
            UIManager:show(InfoMessage:new{ text = ("%s  %s\n%s\n\n%s"):format(m.title, m.version, STATES[m.state] or m.state, m.detail) })
        end }
    end
    return out
end

--- What stands on the right of a piece: how far it is as a line, then the words.
local function progress(p)
    local words = PIECE[p.state] or ""
    if p.state == "run" then words = p.speed and T(_("%1/s"), amount(math.max(0, p.speed))) or "…" end
    local text = require("ui/widget/textwidget"):new{ text = p.state == "offer" and words .. " · " .. amount(p.size) or words, face = require("ui/font"):getFace("infont", 14) }
    if p.have <= 0 and p.state ~= "run" then return text end
    local Style, Size = require("apps/kos/winstyle"), require("ui/size")
    local palette = Style.palette(Style.dark())
    local group = require("ui/widget/horizontalgroup"):new{ align = "center",
        require("ui/widget/progresswidget"):new{ width = Style.dp(72), height = Style.dp(6), percentage = math.min(1, p.have / math.max(1, p.size)), margin_h = 0, margin_v = 0, bordersize = 0,
            radius = Style.dp(3), bgcolor = Style.color(palette.off), fillcolor = Style.color(palette.accent) },
        require("ui/widget/horizontalspan"):new{ width = Size.span.horizontal_default }, text }
    function group:getWidth() return self:getSize().w end
    return group
end

function App:piece(p)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function button(text, f) return { text = text, callback = function() UIManager:close(dialog) f(p) end } end
    local row = {}
    if p.state == "run" or p.state == "wait" then row[1] = button(_("Pause"), Pieces.pause)
    elseif p.state == "offer" or p.state == "skip" then row[1] = button(_("Download"), Pieces.start)
    elseif p.state == "pause" then row[1] = button(_("Go on"), Pieces.start)
    elseif p.state == "fail" then row[1] = button(_("Try again"), Pieces.start) end
    if row[1] and p.state ~= "skip" then row[2] = button(_("Skip this version"), Pieces.skip) end
    row[#row + 1] = button(_("Close"), function() end)
    local lines = { p.title .. "  " .. p.version, amount(p.have) .. " / " .. amount(p.size) }
    if p.about and p.about ~= "" then lines[#lines + 1] = p.about end
    if p.state == "fail" then lines[#lines + 1] = why(p.why) end
    if p.state == "needbase" then lines[#lines + 1] = T(_("It works with UniOS %1 and newer."), p.base) end
    local needs = {}
    for _i, q in ipairs(Pieces.with(Pieces.rows(), p)) do if q ~= p then needs[#needs + 1] = q.title end end
    if #needs > 0 then lines[#lines + 1] = T(_("Comes together with: %1"), table.concat(needs, ", ")) end
    dialog = ButtonDialog:new{ title = table.concat(lines, "\n"), buttons = { row } }
    UIManager:show(dialog)
end

function App:pieces()
    local out = {}
    local last = { skip = 1, needbase = 1 }
    for turn = 0, 1 do
        for _i, p in ipairs(Pieces.rows()) do
            -- what lies in the folder already is in the list below
            if p.state ~= "done" and (last[p.state] or 0) == turn then
                out[#out + 1] = { text = p.title .. "  " .. p.version, dim = turn == 1 or nil, mandatory = turn == 1 and PIECE[p.state] or nil,
                    mandatory_widget = turn == 0 and function() return progress(p) end or nil,
                    callback = function() if turn == 1 then self:piece(p) else Pieces.act(p) end end, hold_callback = function() self:piece(p) end }
            end
        end
    end
    return out
end

--- The user says yes in the browser; the answer comes back to this device only.
function App:connect()
    local Drive, Net = require("apps/kos/drive"), require("apps/kos/telegramnet")
    local key = key()
    if not key then
        UIManager:show(InfoMessage:new{ text = _("This UniOS does not have its key from Google yet. It comes in a full version once the key exists. Until then, put new files in the folder UniOS.") })
        return
    end
    Net.trusted(require("datastorage"):getDataDir() .. "/cache")
    local server = require("socket").bind("127.0.0.1", 0)
    if not server then return end
    local _host, port = server:getsockname()
    local verifier, state = Drive.random(), Drive.random()
    if self.asking then self.asking.stop() end
    self.asking = Net.job(function() return Drive.answer(server, key, port, verifier, state, 300) end, function(account, wrong)
        self.asking = nil
        if account then
            G_reader_settings:saveSetting(Drive.SETTING, account)
            G_reader_settings:delSetting(Drive.GUEST)
            Pieces.permit(true)
            Pieces.sync()
        else
            UIManager:show(InfoMessage:new{ text = why(wrong) })
        end
        if self.window then self:again() end
    end)
    server:close() -- the job has its own hold on it
    require("device"):openLink(Drive.link(key, port, verifier, state))
end

function App:buttons(list, win)
    local s = Modules.summary(list)
    local row = {}
    if #list > 0 and not Pieces.connected() then row[#row + 1] = { text = _("Sign in with Google"), callback = function() self:connect() end } end
    local rest, run = 0, 0
    for _i, p in ipairs(Pieces.rows()) do
        if p.state == "run" or p.state == "wait" then run = run + 1 elseif p.state == "offer" or p.state == "pause" or p.state == "fail" then rest = rest + 1 end
    end
    if run > 0 then row[#row + 1] = { text = _("Pause all"), callback = Pieces.pauseAll }
    elseif rest > 0 then row[#row + 1] = { text = _("Download all"), callback = Pieces.startAll } end
    if s.base then
        row[#row + 1] = { text = T(_("Install UniOS %1"), s.base.version), callback = function()
            if not Modules.install(s.base.detail) then require("apps/kos/openfile").choice("android", s.base.detail).open() end
        end }
    end
    if s.bad > 0 then
        row[#row + 1] = { text = _("Try the left out again"), callback = function()
            Modules.forgive()
            win:refresh()
        end }
    end
    if s.new > 0 then
        row[#row + 1] = { text = _("Close UniOS"), callback = function()
            UIManager:show(ConfirmBox:new{ text = _("Close UniOS now? Open it again, and it uses the new modules."), ok_text = _("Close"), ok_callback = function() UIManager:quit() end })
        end }
    end
    row[#row + 1] = { text = _("Look again"), callback = function()
        win:refresh()
        Pieces.sync()
    end }
    return #row > 3 and { { row[1], row[2] }, { unpack(row, 3) } } or { row } -- no word is cut
end

function App:items(list)
    local out = self:pieces()
    for _i, item in ipairs(items(list)) do out[#out + 1] = item end
    if #list > 0 and Pieces.connected() then
        out[#out + 1] = { text = _("New pieces come by themselves"), mandatory = Pieces.automatic() and _("on") or _("off"), callback = function()
            Pieces.setAutomatic(not Pieces.automatic())
            self:again()
        end }
        out[#out + 1] = { text = _("Google account"), mandatory = _("signed in"), callback = function()
            UIManager:show(ConfirmBox:new{ text = _("Go on as a guest? What this device has stays here, and nothing is synced any more."), ok_text = _("Be a guest"), ok_callback = function()
                local Drive = require("apps/kos/drive")
                Pieces.pauseAll()
                Pieces.permit(false)
                G_reader_settings:delSetting(Drive.SETTING)
                G_reader_settings:makeTrue(Drive.GUEST)
                self:again()
            end })
        end }
    end
    return out
end

--- Builds the window again and stays on the page.
function App:again()
    if self.window then (self.window.moved_to or self.window):refresh() end
end

function App:launchApp()
    if self.window then return require("apps/kos/windows").raise(self.window.moved_to or self.window) end
    local menu, head
    local deaf = Pieces.listen(function(what)
        if what ~= "progress" or not menu then return self:again() end
        local list = Modules.list()
        menu.item_table = self:items(list)
        menu:updateItems(nil, true)
        head:setText(headline(list))
    end)
    self.window = require("apps/kos/appwindow"):open{
        title = _("Modules"),
        on_close = function() self.window, menu = nil, nil deaf() end,
        build = function(win, width, height)
            local list = Modules.list()
            local page = menu and menu.page or 1
            head = require("ui/widget/textboxwidget"):new{ text = headline(list), face = require("ui/font"):getFace("smallinfofont"), width = width }
            for _i, p in ipairs(Pieces.rows()) do
                if p.state == "run" then require("apps/kos/ui/loading").start(head, { parent = win, painting = true }) break end
            end
            local missing = #Modules.summary(list).missing
            if missing > 0 and head:getSize().h > height / 3 then -- the names would cover the list and the buttons; the list has them too
                head:setText(T(_("%1 files are missing. Tap a program below to see which."), missing))
            end
            return { y = {
                [1] = head,
                [2] = { rest = 0.4, function(w, h)
                    menu = require("ui/widget/menu"):new{ width = w, height = h, no_title = true, is_borderless = true, is_popout = false, item_table = self:items(list), show_parent = win,
                        onMenuSelect = function(_self, item) item.callback() return true end,
                        onMenuHold = function(_self, item) if item.hold_callback then item.hold_callback() end return true end }
                    if page > 1 and page <= (menu.page_num or 1) then menu:onGotoPage(page) end
                    return menu
                end },
                [-1] = require("ui/widget/buttontable"):new{ width = width, buttons = self:buttons(list, win), show_parent = win },
            } }
        end,
    }
    if Pieces.connected() then Pieces.sync() end
end

return App
