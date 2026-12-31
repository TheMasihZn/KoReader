-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Puts an optimized layout into KOReader's own on-screen keyboard.

A layout is the 30-key block of QWERTY written row by row ("qwertyuiopasdfghjkl;zxcvbnm,./"),
as the optimizer (this plugin, the Q app, LaTeX/keyboard/optimize.lua) writes it after
"layout string (row by row): ". KOReader's English keyboard has no ";" or "/" key in its letter
rows, so only the 26 letters move: a letter the optimizer put on a punctuation key takes, in
reading order, the place of a punctuation mark the optimizer put on a letter key.

Pure Lua (5.1 / LuaJIT / 5.4): no KOReader module is needed, so it is tested on a desktop.

    KeyInject.parse(text)              --> layout string or nil (from a report file or a bare string)
    KeyInject.letterMap(layout)        --> { q = "b", w = "c", ... } for all 26 letters, or nil, err
    KeyInject.newestInDir(dir, lfs)    --> path, layout of the newest layout file in Q/keyboard
]]

local KeyInject = {}

KeyInject.QWERTY = "qwertyuiopasdfghjkl;zxcvbnm,./"
-- Optimized for the built-in English sample with ; , . / kept in place (LaTeX/keyboard, seed 42).
KeyInject.DEFAULT = "bcplmqiujksrtnhdoae;zvwfxyg,./"
KeyInject.LANG = "qk" -- keyboard id in KOReader's keyboard list ("qk" shows on the globe key)

local function isLetter(c) return c:match("^%a$") ~= nil end

--- Checks a 30-char layout: the QWERTY characters, each once, lower case.
function KeyInject.valid(layout)
    if type(layout) ~= "string" or #layout ~= #KeyInject.QWERTY then return false end
    local want, seen = {}, {}
    for c in KeyInject.QWERTY:gmatch(".") do want[c] = true end
    for c in layout:gmatch(".") do
        if not want[c] or seen[c] then return false end
        seen[c] = true
    end
    return true
end

--- The layout in a report text (either optimizer's format) or a bare layout string.
function KeyInject.parse(text)
    if type(text) ~= "string" then return nil end
    local s = text:match("layout string %(row by row%):%s*(%S+)")
        or text:match('"optimized"%s*:%s*{[^}]-"keys"%s*:%s*"([^"]+)"') -- optimize.lua --json (Q app assets)
        or text:match("^%s*(%S+)%s*$")
    if s then s = s:lower() end
    if KeyInject.valid(s) then return s end
    return nil
end

--- QWERTY letter -> letter that goes on that key.
function KeyInject.letterMap(layout)
    if not KeyInject.valid(layout) then return nil, "not a 30-key layout: " .. tostring(layout) end
    local map, homeless, freeSlots = {}, {}, {}
    for i = 1, #layout do
        local q, n = KeyInject.QWERTY:sub(i, i), layout:sub(i, i)
        if isLetter(q) then
            if isLetter(n) then map[q] = n else freeSlots[#freeSlots + 1] = q end
        elseif isLetter(n) then
            homeless[#homeless + 1] = n
        end
    end
    for i, q in ipairs(freeSlots) do map[q] = homeless[i] end
    return map
end

--- The letter rows as KOReader will show them (for menus and tests).
function KeyInject.preview(layout)
    local map = KeyInject.letterMap(layout)
    if not map then return nil end
    local rows = { "qwertyuiop", "asdfghjkl", "zxcvbnm" }
    for i, r in ipairs(rows) do rows[i] = (r:gsub("%a", map)):upper() end
    return table.concat(rows, "\n")
end

--- Newest file in dir whose content holds a layout. lfs = libs/libkoreader-lfs (or lfs on a desktop).
function KeyInject.newestInDir(dir, lfs)
    if lfs.attributes(dir, "mode") ~= "directory" then return nil end
    local best, bestTime, bestLayout
    for name in lfs.dir(dir) do
        if name:match("%.txt$") then
            local path = dir .. "/" .. name
            local mtime = lfs.attributes(path, "modification") or 0
            if not bestTime or mtime > bestTime or (mtime == bestTime and name > best:match("[^/]*$")) then
                local f = io.open(path, "rb")
                local layout = f and KeyInject.parse(f:read("*a"))
                if f then f:close() end
                if layout then best, bestTime, bestLayout = path, mtime, layout end
            end
        end
    end
    return best, bestLayout
end

return KeyInject
