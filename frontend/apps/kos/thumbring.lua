-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The functions around the thumb area (apps/kos/thumbinput.lua), like the bezel of a watch.

    ThumbRing.offer{ id = "confirm", text = "Confirm", icon = "kos.win.tick", callback = fn }   -> false while the area is off
    ThumbRing.withdraw("confirm")
    ThumbRing.functions()      the user's own functions (ids of apps/kos/actions.lua), setting kos_thumb_ring

What is offered comes first, nearest to where the ring begins. More functions than places: the last place is "More", and
choosing it turns the ring to the next ones.
]]

local _ = require("gettext")

local ThumbRing = {
    DEFAULT = { "system.back", "system.home", "system.windows", "system.notifications", "system.tiles", "system.louder",
        "system.quieter", "system.brighter", "system.darker", "system.screenshot", "system.lock", "system.characters" },
}

local offers, first, changed = {}, 1, nil

function ThumbRing.onChange(fn) changed = fn end
local function tell() first = 1 if changed then changed() end end

function ThumbRing.withdraw(id)
    for i, o in ipairs(offers) do
        if o.id == id then table.remove(offers, i) tell() return true end
    end
    return false
end

function ThumbRing.offer(o)
    if not require("apps/kos/thumbinput").shown() then return false end
    for i, had in ipairs(offers) do if had.id == o.id then table.remove(offers, i) break end end
    offers[#offers + 1] = o
    tell()
    return true
end

function ThumbRing.functions()
    return G_reader_settings:readSetting("kos_thumb_ring") or ThumbRing.DEFAULT
end

function ThumbRing.setFunctions(list)
    if list then G_reader_settings:saveSetting("kos_thumb_ring", list) else G_reader_settings:delSetting("kos_thumb_ring") end
    tell()
end

--- Everything that wants a place: { { id, text, icon, icon_file, again, callback }, ... }.
function ThumbRing.items()
    local out = {}
    for _i, o in ipairs(offers) do out[#out + 1] = { id = o.id, text = o.text, icon = o.icon, icon_file = o.icon_file, callback = o.callback, offered = true } end
    local Actions = require("apps/kos/actions")
    for _i, id in ipairs(ThumbRing.functions()) do
        local a = Actions.get(id)
        if a then
            out[#out + 1] = { id = id, text = a.title, icon = a.icon, icon_file = a.icon_file, again = a.again, callback = function()
                return Actions.run(id)
            end }
        end
    end
    return out
end

--- Pure: what stands where. `place(list)` says how many of a list find a place.
-- @return the items to show, the last one { id = "more" } when there are others
function ThumbRing.page(items, from, place)
    if from > #items then from = 1 end
    local rest = {}
    for i = from, #items do rest[#rest + 1] = items[i] end
    if from == 1 and place(rest) >= #rest then return rest, nil end
    local more = { id = "more", text = _("More"), icon = "kos.win.more" }
    for n = #rest, 1, -1 do
        local try = {}
        for i = 1, n do try[i] = rest[i] end
        try[n + 1] = more
        if place(try) >= n + 1 then return try, from + n end
    end
    return {}, nil
end

function ThumbRing.shownItems(place)
    local items, next_first = ThumbRing.page(ThumbRing.items(), first, place)
    local last = items[#items]
    if last and last.id == "more" then
        last.callback = function() first = next_first if changed then changed() end return true end
    end
    return items
end

return ThumbRing
