-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Where the pointer was at any moment, kept as its changes only: between two changes it stands still.

    PointerTrail.moved(x, y, source)        apps/kos/pointer.lua calls it on every change ("stick"), a finger too ("touch")
    PointerTrail.at(ms)                     { x, y, source, at } at that clock time, or nil
    PointerTrail.rest(from, to)             where it stood longest between two times: what was meant by "here"
    PointerTrail.changes(from, to)          the changes in between
    PointerTrail.words(words)               { { word, x, y, moved = { { x, y, at }, … } }, … } for { { word, from, to }, … }
    PointerTrail.say(words, what)           the sentence with the places written in, for a language model

Times are clock time in ms, like the transcript's. x and y are pixels of the whole screen. Nothing is written to disk
here (apps/kos/pointing.lua writes the places of a spoken sentence).
]]

local PointerTrail = {
    KEEP = 2000,        -- changes
    NEAR = 24,          -- px: a trembling thumb hasn't moved
}

local list = {}

local function clock()
    local time = require("ui/time")
    return math.floor(time.to_ms(time.realtime()))
end

function PointerTrail.moved(x, y, source, at)
    at = at or clock()
    x, y = math.floor(x + 0.5), math.floor(y + 0.5)
    local last = list[#list]
    if last and last.x == x and last.y == y then return end
    if last and at < last.at then at = last.at end -- the clock was set back
    list[#list + 1] = { x = x, y = y, source = source, at = at }
    if #list > PointerTrail.KEEP then
        local new = {}
        for i = math.floor(PointerTrail.KEEP / 2), #list do new[#new + 1] = list[i] end
        list = new
    end
end

function PointerTrail.clear() list = {} end

local function indexAt(ms)
    local low, high = 0, #list
    while low < high do
        local mid = math.ceil((low + high) / 2)
        if list[mid].at <= ms then low = mid else high = mid - 1 end
    end
    return low
end

function PointerTrail.at(ms) return list[indexAt(ms)] end

function PointerTrail.changes(from, to)
    local out = {}
    for i = indexAt(from) + 1, #list do
        if list[i].at > to then break end
        out[#out + 1] = list[i]
    end
    return out
end

local function near(a, b) return math.abs(a.x - b.x) <= PointerTrail.NEAR and math.abs(a.y - b.y) <= PointerTrail.NEAR end

function PointerTrail.rest(from, to)
    local first = indexAt(from)
    local best, longest
    local i = math.max(1, first)
    while list[i] and list[i].at <= to do
        local j = i
        while list[j + 1] and list[j + 1].at <= to and near(list[i], list[j + 1]) do j = j + 1 end
        local ended = list[j + 1] and math.min(to, list[j + 1].at) or to
        local stood = ended - math.max(from, list[i].at)
        if not longest or stood >= longest then best, longest = list[j], stood end
        i = j + 1
    end
    return best
end

function PointerTrail.words(words)
    local out = {}
    for _i, w in ipairs(words) do
        local at = PointerTrail.at(w[2])
        local moved = {}
        for _j, c in ipairs(PointerTrail.changes(w[2], w[3])) do
            local before = moved[#moved] or at
            if not before or not near(before, c) then moved[#moved + 1] = c end
        end
        out[#out + 1] = { w[1], at and at.x, at and at.y, moved = moved }
    end
    return out
end

--- "put this ⟨1⟩ here ⟨2⟩" and "⟨1⟩ x=120 y=300: Save". A place is named once, where the pointer comes to it.
-- what(place) may tell what lies there.
function PointerTrail.say(words, what)
    local text, places, last = {}, {}, nil
    local function mark(p)
        if not p.x or (last and near(last, p)) then return end
        last = p
        local on = what and what(p)
        places[#places + 1] = string.format("⟨%d⟩ x=%d y=%d%s", #places + 1, p.x, p.y, on and on ~= "" and ": " .. on or "")
        text[#text + 1] = "⟨" .. #places .. "⟩"
    end
    for _i, w in ipairs(PointerTrail.words(words)) do
        text[#text + 1] = w[1]
        mark({ x = w[2], y = w[3] })
        local final = w.moved[#w.moved]
        if final then mark(final) end
    end
    return table.concat(text, " "), table.concat(places, "\n")
end

return PointerTrail
