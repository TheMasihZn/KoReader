-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- LaTeX keys and own keys on the main keyboard (apps/kos/texkeys.lua): masih's lim key, a new own key, and back to the letters.
dofile(DIR .. "/pre.lua")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local n, failed = 0, 0
local function log(...) io.stderr:write("DRIVE ", table.concat({ ... }, " "), "\n") end
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 log("FAIL", what) end end
local function shot(name) UIManager:forceRePaint() Screen:shot(OUT .. "/" .. TAG .. "-" .. name .. ".png") end
G_reader_settings:saveSetting("q_root", os.getenv("HOME") .. "/Q")
G_reader_settings:saveSetting("virtual_keyboard_enabled", true)
local dialog, kb
local function key(label)
    local function look(w, depth)
        if type(w) ~= "table" or depth > 14 then return end
        if w.label == label and w.callback then return w end
        for i = 1, #w do local hit = look(w[i], depth + 1) if hit then return hit end end
    end
    return look(kb, 0)
end
local steps = {
    function()
        dialog = require("ui/widget/inputdialog"):new{ title = "Note", input = "", buttons = { { { text = "OK", callback = function() end } } } }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end,
    function() kb = dialog._input_widget.keyboard check(kb.has_tex_keys, "the keyboard has the page") kb:texPage(true) end,
    function()
        shot("page")
        local lim = key("lim t→∞")
        check(lim, "masih's key is there")
        if lim then lim.callback() end
        kb:addChar("x")
        check(dialog:getInputText() == "\\lim_{t \\to \\infty}(x)", "typed inside the brackets: " .. dialog:getInputText())
        check(key("α") and key("+"), "LaTeX keys and the key for new ones")
        if key("+") then key("+").callback() end
    end,
    function()
        local d = UIManager:getTopmostVisibleWidget()
        shot("new")
        check(d ~= dialog, "the dialog for a new key")
        local all = UIManager._window_stack
        for i = #all, 1, -1 do if all[i].widget.input_fields then d = all[i].widget break end end
        check(d.input_fields, "with two fields")
        d.input_fields[1]:setText("vec")
        d.input_fields[2]:setText("\\vec{‸}")
        for _, row in ipairs(d.buttons) do for _, b in ipairs(row) do if b.is_enter_default then b.callback() end end end
    end,
    function()
        dialog:onShowKeyboard()
        kb = dialog._input_widget.keyboard
        if not kb.tex_page then kb:texPage(true) end
        shot("added")
        check(key("vec"), "the new key is on the page")
        local f = io.open(os.getenv("HOME") .. "/Q/keyboard/keys.tsv")
        check(f and f:read("*a"):find("vec\t\\vec{{cursor}}", 1, true), "and in the file")
        if f then f:close() end
        kb:texPage(false)
        check(not key("vec") and key("q"), "∑ again: the letters")
    end,
}
local i = 0
local function step()
    i = i + 1
    if not steps[i] then log(n .. " checks, " .. failed .. " failed") return UIManager:quit(failed == 0 and 0 or 1) end
    UIManager:scheduleIn(0.7, function()
        local ok, err = xpcall(steps[i], debug.traceback)
        if not ok then check(false, err) end
        step()
    end)
end
step()
