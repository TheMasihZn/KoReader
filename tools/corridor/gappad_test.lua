-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tools/corridor/gappad_test.lua   (from the repository root)
-- With "write" as argument it writes the function's .output anew instead of checking it.
package.path = "frontend/?.lua;" .. package.path
local G = dofile("frontend/apps/kos/gappad.lua")
local checks, fails = 0, 0
local function check(ok, what) checks = checks + 1; if not ok then fails = fails + 1; print("FAIL " .. what) end end

local function show(steps) return steps and (table.concat(steps, "; "):gsub("\n", "\\n")) or "none" end
local function answer(line)
    local what, rest = line:match("^(%S+) (.*)$")
    if what == "steps" then return show(G.steps(rest)) end
    if what == "keys" then
        local items = G.parse((rest:gsub("|", "\n")))
        if not items then return "error" end
        local out = {}
        for _, item in ipairs(items) do
            local steps = G.steps(item.action)
            if steps then out[#out + 1] = item.label .. " (" .. (G.iconOf(item, steps) or "label") .. "): " .. show(steps) end
        end
        return table.concat(out, " | ")
    end
    local n = {}
    for v in rest:gmatch("%S+") do n[#n + 1] = tonumber(v) end
    if what == "walk" then
        local dir, count, x, y = G.walk(n[1], n[2], n[3])
        return ("%s %d rest %g,%g"):format(dir or "none", count, x, y)
    end
    local out = {}
    for _, r in ipairs(G.place(n[1], n[2], n[3], n[4])) do out[#out + 1] = ("%d,%d,%d,%d"):format(r.x, r.y, r.w, r.h) end
    return #out > 0 and table.concat(out, " ") or "none"
end

local base = "functions/gapPad.function/gapPad"
local answers = {}
for line in io.lines(base .. ".input") do answers[#answers + 1] = { line, answer(line) } end
if arg[1] == "write" then
    local f = assert(io.open(base .. ".output", "w"))
    for _, a in ipairs(answers) do f:write(a[2], "\n") end
    f:close()
    return
end
local i = 0
for line in io.lines(base .. ".output") do
    i = i + 1
    check(answers[i] and answers[i][2] == line, ("%s: %s, expected %s"):format(answers[i] and answers[i][1] or "?", answers[i] and answers[i][2] or "nothing", line))
end
check(i == #answers, "as many answers as questions")

-- the text field: a stand-in for InputText
local clip = ""
package.loaded["device"] = { input = { setClipboardText = function(t) clip = t end, getClipboardText = function() return clip end } }
local Box = {}
Box.__index = Box
local function box(text, pos)
    local b = setmetatable({ charlist = {}, text = text, charpos = pos }, Box)
    for c in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do b.charlist[#b.charlist + 1] = c end
    return b
end
function Box:sync() self.text = table.concat(self.charlist) end
function Box:leftChar() self.charpos = math.max(1, self.charpos - 1) end
function Box:rightChar() self.charpos = math.min(#self.charlist + 1, self.charpos + 1) end
function Box:goToEnd() self.charpos = #self.charlist + 1 end
function Box:moveCursorToCharPos(p) self.charpos = p end
function Box:getStringPos() return 1, #self.charlist end
function Box:addChars(t) for c in t:gmatch("[%z\1-\127\194-\244][\128-\191]*") do table.insert(self.charlist, self.charpos, c) self.charpos = self.charpos + 1 end self:sync() end
function Box:delSelection(a, z) for k = z, a, -1 do table.remove(self.charlist, k) end self.charpos = a self:sync() end
function Box:delChar() if self.charpos > 1 then self:delSelection(self.charpos - 1, self.charpos - 1) end end
local function run(b, action)
    b.f = b.f or setmetatable({ box = b }, G.Field)
    for _, s in ipairs(G.steps(action)) do b.f:run(s) end
    return b.text
end

local b = box("سلام دنیا", 10)
run(b, "keys:shift+left shift+left shift+left shift+left ctrl+c")
check(clip == "دنیا", "copies what is selected")
check(run(b, "keys:ctrl+x") == "سلام " and clip == "دنیا", "cut")
check(run(b, "keys:ctrl+v ctrl+v") == "سلام دنیادنیا", "paste twice")
b = box("one two", 8)
check(run(b, "keys:ctrl+a z") == "z", "typing replaces the selection")
b = box("one two", 8)
run(b, "keys:ctrl+left") check(b.charpos == 5, "a word to the left")
run(b, "keys:ctrl+left ctrl+right") check(b.charpos == 4, "a word to the right")
run(b, "keys:shift+right")
b:addChars("X") -- typed on the keyboard: the selection is over
check(b.f:selection() == nil, "typing ends the selection")
b = box("abc", 4)
run(b, "keys:shift+left right") check(b.f:selection() == nil and b.charpos == 4, "moving ends the selection")
check(run(b, "keys:shift+left backspace") == "ab", "backspace deletes the selection")
b = box("line", 2)
run(b, "keys:ctrl+c") check(clip == "line", "nothing selected: the line")
clip = "before"
b = box("secret", 7) b.text_type = "password"
check(run(b, "keys:ctrl+a ctrl+x") == "secret" and clip == "before", "a password is never copied")
b = box("", 1)
check(run(b, "keys:ctrl+a ctrl+c left backspace") == "", "an empty field")
print(("%d checks, %d failed"):format(checks, fails))
os.exit(fails == 0)
