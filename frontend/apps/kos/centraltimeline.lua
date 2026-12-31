-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
All chats of one person on one round timeline (functions/centralTimeline.function).

masih, 2026-12-31: one person led all these chats at the same time and jumped from one to the other, so the snapshots of all of them belong on one
timeline, like the Sacred Timeline in Loki: round, message by message with knots, strands that leave it and come back where they ended. Its beginning
and its end are not joined yet, so they miss each other a little. A strand that is not tied in hangs outside, ready to be pruned; a click ties it in.
It is the disk around the black hole of the endless table: radius 1 is the rim of the hole.

    local chat = T.read("0025.snapshot", text)      .snapshot, .snapshot.md, .srt, .csv or one of our chats as .md; nothing of the text is lost
        chat.id, .title, .by, .follows              chat.blocks: { { text =, who =, how =, t =, to =, exact =, chat = } … } in the order of the file
        t, to = minutes since 1970, UTC             exact = false: only the day is known. A block without t has no time (a heading, a list)
    local line = T.join({ chat … }, state)          state[id] = "tied", "loose" or "pruned"; without it: tied when it follows a snapshot or is followed (not what T.write made)
        line.strands, line.order                    order: every message of the tied strands once, by time; line.all: also the loose ones
    T.together(messages, minutes)                   the messages written at the same time in different chats: { { from =, to = } … } into messages
    T.talk(line, { { chat = id, from =, to = } … }) stretches of several chats (numbers of blocks) as one conversation of one person
    T.write(messages, head)                         that conversation as a .snapshot, which T.read reads again
    T.shape(line, values, formulas)                 where everything lies: .trunk (fibres), .strands { chat, loose, points, knots }, .inner, .outer
    T.hit(shape, x, y, reach)                       { strand =, knot =, distance = } or nil
    T.load(folder), T.save(folder, state)           chats, state of <Q>/snapshots; the state lies beside them in timeline.tsv
    T.stateRead(text), T.stateWrite(state)          one line for each strand: word, tab, id
Plain Lua, no widgets; IntelliJ runs this same file. Test: tests/kos/centraltimelinetest.lua.
]]
local Mathc = require("apps/kos/mathc")

local T = {}

local floor, max, min = math.floor, math.max, math.min

--- The look, in the language of all .formulas files. The numbers are inputs: IntelliJ and UniOS can change them.
T.FORMULAS = [[
# Central timeline
% u goes from 0 (first message) to 1 (now), v from 0 to 1 along one strand; radius 1 is the rim of the black hole
gap = 0.035
% the two ends are not joined yet: they miss each other, less and less the more strands are tied in
least = 0.008
most = 0.05
miss = least + most·open
angle = −π/2 + π·gap + 2·π·(1 − gap)·u
middle = 1.22
trunk = middle + miss·(u − 0.5)
% the trunk is woven of fibres; near its two ends they come apart
fibre_waves = 9.37
thickness = 0.01
apart = 1 + 2.5·(exp(−u·40) + exp(−(1 − u)·40))
fibre = trunk + thickness·apart·sin(2·π·(fibre_waves·u + phase))
% a strand leaves the trunk and comes back with the smooth step 6p⁵ − 15p⁴ + 10p³, flat at both ends
% a short strand goes less far out, so it stays an arc
edge = 0.42
far = 0.25 + 0.75·min(1, 9·length)
p = min(1, v/edge)
q = min(1, (1 − v)/edge)
lift = p^3·(p·(6·p − 15) + 10)·q^3·(q·(6·q − 15) + 10)
width = 0.13
strand = trunk + side·width·lane·far·lift
% a strand that is not tied in hangs outside; its ends reach nothing
outside = 1.44
room = 0.12
loose = outside + room·lane + 0.02·(1 − lift) + 0.006·sin(2·π·(3·v + phase))
% from message to message; long silence counts little
step = 1 + ln(1 + silence/60)
]]
T.TOGETHER = 5 -- minutes
T.JOINED = "one conversation of one person, joined from several chats by time"

-- ------------------------------------------------------------------------------------------------ time

--- Days since 1970 of a date (Gregorian).
local function days(y, m, d)
    if m <= 2 then y = y - 1 m = m + 12 end
    return 365 * y + floor(y / 4) - floor(y / 100) + floor(y / 400) + floor((153 * (m - 3) + 2) / 5) + d - 719469
end

local function date(n)
    n = n + 719468
    local era = floor(n / 146097)
    local e = n - era * 146097
    local yoe = floor((e - floor(e / 1460) + floor(e / 36524) - floor(e / 146096)) / 365)
    local doy = e - (365 * yoe + floor(yoe / 4) - floor(yoe / 100))
    local mp = floor((5 * doy + 2) / 153)
    local m = mp < 10 and mp + 3 or mp - 9
    return yoe + era * 400 + (m <= 2 and 1 or 0), m, doy - floor((153 * mp + 2) / 5) + 1
end

--- Rome's minutes before UTC on a local minute: summer time from the last Sunday of March to that of October, both at one o'clock UTC.
local function rome(t)
    local y = date(floor(t / 1440))
    local function sunday(m)
        local last = days(y, m, 31)
        return (last - (last + 4) % 7) * 1440 + 60
    end
    return t - 60 >= sunday(3) and t - 120 < sunday(10) and 120 or 60
end

--- "2026-12-31 21:42" of minutes since 1970, in Rome's time or with the zone given.
function T.clock(t, zone)
    local l = t + (zone or (rome(t + 60)))
    local y, m, d = date(floor(l / 1440))
    return ("%04d-%02d-%02d"):format(y, m, d), ("%02d:%02d"):format(floor(l % 1440 / 60), floor(l % 60))
end

local function good(m, d) return m >= 1 and m <= 12 and d >= 1 and d <= 31 end

--- A time at the start of `s`. `day`: the day the file is at; `zone`: of the file. Returns { t, to, exact, day }, rest.
local function time(s, day, zone)
    local bare = s:gsub("^~%s*", "")
    -- 2026.12.12.14.00.00.000 --> 2026.12.12.14.01.00.000
    local y, m, d, h, i, rest = bare:match("^(%d%d%d%d)%.(%d%d)%.(%d%d)%.(%d%d)%.(%d%d)%.%d%d%.%d%d%d(.*)$")
    if y then
        local t = days(tonumber(y), tonumber(m), tonumber(d)) * 1440 + h * 60 + i
        local z = zone.of(t)
        local out = { t = t - z, to = t - z, exact = true }
        local after = rest:match("^%s*%-%->%s*(.*)$")
        if after then
            local e = time(after, day, zone)
            if e then out.to = max(out.t, e.t) end
            rest = after:gsub("^[%d%.]+", "")
        end
        return out, rest
    end
    local own
    y, m, d, rest = bare:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)(.*)$")
    if not y then
        m, d, rest = bare:match("^(%d%d)%-(%d%d)([ :].*)$")
        if m and not day then m = nil end
        if m then y = date(day) end
    end
    if y then
        m, d = tonumber(m), tonumber(d)
        if not good(m, d) then return nil end
        own = days(tonumber(y), m, d)
    else
        rest = bare
        if not day or not rest:match("^%d%d?:%d%d") then return nil end
    end
    local at = own or day
    local iso, h1, m1, after = rest:match("^([T ]?)%s*~?(%d%d?):(%d%d)(.*)$")
    if not h1 or tonumber(h1) > 24 or tonumber(m1) > 59 then
        if not own or rest:match("^%w") then return nil end
        local t = own * 1440 + 720
        return { t = t - zone.of(t), to = t - zone.of(t), exact = false, day = own }, rest
    end
    local t = at * 1440 + h1 * 60 + m1
    after = after:gsub("^:%d%d%.?%d*", "")
    local z
    local sign, zh, zm = after:match("^([%+%-])(%d%d):(%d%d)")
    if after:match("^Z") then z, after = 0, after:sub(2)
    elseif sign and (zh .. zm == "0000" or tonumber(zh) <= 14 and iso == "T" and sign == "+") then
        z, after = (sign == "+" and 1 or -1) * (zh * 60 + zm), after:sub(7)
    end
    z = z or (iso == "T" and zone.iso or nil) or zone.of(t)
    local out = { t = t - z, to = t - z, exact = true, day = own }
    -- 16:06-16:15, 02:17–02:32, 01:20 → 02:15
    local dash, h2, m2, tail = after:match("^%s*([%-–→>]+)%s*(%d%d):(%d%d)(.*)$")
    if dash then
        local to = at * 1440 + h2 * 60 + m2 - z
        if to < out.t then to = to + 1440 end
        out.to, after = to, tail
    end
    return out, after
end

--- Which times a file means: those of Rome unless it says otherwise.
local function zoneOf(head)
    local fixed, iso
    head = "\n" .. head .. "\n" -- no %f here: LuaJ fails with it at the end of a text
    local low = head:lower()
    local sign, h, m = head:match("[^%w]time:[^\n]-%d%d:%d%d([%+%-])(%d%d):(%d%d)")
    if h then fixed = (sign == "+" and 1 or -1) * (h * 60 + m) end
    if low:match("times[^\n]- utc[^%w%+]") or low:match("started %d[^\n]- utc[^%w%+]") then fixed = 0 end
    local plus = low:match("utc%+(%d+)")
    if plus and tonumber(plus) <= 14 and fixed ~= 0 then fixed = plus * 60 end
    iso = 0 -- 2026-12-04T00:46 without a zone is UTC in our snapshots
    return { of = function(t) return fixed or rome(t) end, iso = iso }
end

-- ------------------------------------------------------------------------------------------------ reading

local WHO = { masih = "Masih", ["مسیح"] = "Masih", claude = "Claude", gemini = "Gemini", parsa = "Parsa", antigravity = "Antigravity", jarvis = "Jarvis",
              user = "Masih", human = "Masih", assistant = "Claude", ["you"] = "Masih" }

local function person(name)
    if not name then return nil end
    name = name:gsub("^[%s%*\"]+", ""):gsub("[%s%*\"]+$", "")
    if name == "" then return nil end
    return WHO[name:lower()] or name
end

--- "- Masih (voice): …", "  -> Claude: …", "Gemini [the chat]: …": who says it, and the rest.
local function speaker(s)
    local bare = s:gsub("^[%s%-–>→%*]+", "")
    local name, more, rest = bare:match("^([^%s:%(%[,]+)([^:\"]-):%s*(.*)$")
    if not name or not WHO[name:lower()] then return nil end
    local chat = more:match("^%s*%[(.-)%]%s*$")
    if not chat and more ~= "" and not more:match("^%s*%(.*%)%s*$") then return nil end
    return WHO[name:lower()], rest, chat, not chat and more:match("%((.*)%)") or nil
end

local function lines(text)
    local out = {}
    for l in (text .. "\n"):gmatch("(.-)\r?\n") do out[#out + 1] = l end
    if out[#out] == "" then out[#out] = nil end
    return out
end

local function unquote(s)
    local inner = s:match('^"(.*)"%s*$')
    return inner or s
end

local function csv(text)
    local rows, row, cell, i, quoted = {}, {}, {}, 1, false
    text = text:gsub("\r\n", "\n")
    if text:sub(-1) ~= "\n" then text = text .. "\n" end
    while i <= #text do
        if quoted then
            local q = text:find('"', i, true)
            if not q then cell[#cell + 1] = text:sub(i) break end
            cell[#cell + 1] = text:sub(i, q - 1)
            if text:sub(q + 1, q + 1) == '"' then cell[#cell + 1] = '"' i = q + 2 else quoted, i = false, q + 1 end
        else
            local q = text:find('[",\n]', i)
            if not q then break end
            cell[#cell + 1] = text:sub(i, q - 1)
            local c = text:sub(q, q)
            i = q + 1
            if c == '"' then quoted = true
            else
                row[#row + 1] = table.concat(cell)
                cell = {}
                if c == "\n" then
                    if #row > 1 or row[1] ~= "" then rows[#rows + 1] = row end
                    row = {}
                end
            end
        end
    end
    return rows
end

local function readCsv(chat, text)
    local rows = csv(text)
    local at = {}
    for i, name in ipairs(rows[1] or {}) do at[name:lower():gsub("^%s+", ""):gsub("%s+$", "")] = i end
    local when, who, what = at.time or at.timestamp or at.date, at.speaker or at.who, at.text or at.content
    if not what then return nil end
    local zone, day = zoneOf(""), nil
    for i = 2, #rows do
        local r = rows[i]
        local b = { text = r[what] or "", who = person(who and r[who]), chat = at.session and r[at.session] or nil }
        local t = when and r[when] and time(r[when], day, zone)
        if t then
            b.t, b.to, b.exact = t.t, t.to, t.exact
            day = t.day or day
        end
        chat.blocks[#chat.blocks + 1] = b
    end
    return chat
end

local function readText(chat, text)
    local all = lines(text)
    local head = {}
    for i = 1, min(#all, 25) do head[i] = all[i] end
    head = table.concat(head, "\n")
    local zone = zoneOf(head)
    chat.title = head:match("^# ([^\n]+)") or head:match('chat "([^"\n]+)"') or head:match('session: *"([^"\n]+)"') or head:match('session "([^"\n]+)"')
    chat.by = head:match("writtenBy: *([%w]+)")
    local follows = head:match("follows: *([^\n]+)")
    for id in (follows or ""):gmatch('"([^"]+)"') do chat.follows[#chat.follows + 1] = id end
    local y, m, d = head:match("time: *(%d%d%d%d)%-(%d%d)%-(%d%d)")
    if not y then y, m, d = head:match("(%d%d%d%d)%-(%d%d)%-(%d%d)") end
    local day = y and good(tonumber(m), tonumber(d)) and days(tonumber(y), tonumber(m), tonumber(d)) or nil
    local ours = ("\n" .. text):find("\n## [^\n]- · %d%d%d%d%-%d%d%-%d%d %d%d:%d%d") ~= nil -- one of our chats: only its headings begin a message
    if chat.id:lower():match("%.md$") and not chat.id:lower():match("%.snapshot%.md$") and not ours then return nil end -- some other page
    if ours then zone = { of = function() return 0 end } end -- their times are UTC

    local joined = head:find("\ntype: " .. T.JOINED, 1, true) ~= nil -- written by T.write: what is indented belongs to the message above
    chat.joined = joined or nil

    local block, last, topic, srt
    local function put(b)
        chat.blocks[#chat.blocks + 1] = b
        block = b
        return b
    end
    local function add(l)
        if not block then put{ lines = {} } end
        block.lines[#block.lines + 1] = l
    end
    local function begin(t, who, rest, where, how)
        last = put{ lines = { rest }, t = t.t, to = t.to, exact = t.exact, who = who, chat = where or topic, how = how }
    end
    for i, l in ipairs(all) do
        local indent, s = l:match("^(%s*)(.*)$")
        local bullet = s:match("^[%-–]%s+(.*)$")
        local bare = unquote(bullet or s)
        local quoted = bare ~= (bullet or s)
        if ours then
            local who, when = s:match("^## (.-) · (%d%d%d%d%-%d%d%-%d%d %d%d:%d%d)%s*$")
            if who then
                begin(time(when, day, zone), person(who))
                block.lines = {}
            else add(l) end
        elseif joined and last and (indent ~= "" or s == "") then add((l:gsub("^    ", "")))
        elseif s == "" then
            if block then add(l) end
        else
            local comment = s:match("^#+[%s%-]*(%d%d%d%d%-%d%d%-%d%d)[%s%-]*$")
            local t, rest
            if comment then
                day = time(comment, day, zone).day
            elseif not s:match("^#") then t, rest = time(bare, day, zone) end
            if comment then put{ lines = { l } } last = nil
            elseif t and t.exact == false and quoted then add(l) -- a date in a quotation is no message
            elseif t then
                day = t.day or day
                srt = rest:match("^%s*$") and s:find("-->", 1, true) ~= nil
                rest = rest:gsub("^[%s:%-–—]+", "")
                topic = t.exact == false and rest:match('chat "([^"]+)"') or t.day and rest:match('chat "([^"]+)"') or (not t.day and topic) or nil
                local parts = {}
                if rest:match("^|") then for p in (rest .. "|"):gmatch("%s*(.-)%s*|") do if p ~= "" then parts[#parts + 1] = p end end end
                if #parts >= 2 then
                    begin(t, person(parts[1]), table.concat(parts, " | ", 2))
                elseif #parts == 1 then -- "17:45 | …" under verbatim: his own words
                    begin(t, "Masih", parts[1])
                else
                    local who, what, where, how = speaker(rest)
                    begin(t, who, what or rest, where, how)
                end
                if srt then block.lines = {} last.srt = t end
            elseif srt and last and (s:match("^%[INPUT%]") or s:match("^%[OUTPUT%]")) then
                local out = s:match("^%[OUTPUT%]") ~= nil
                local when = last.srt
                if #last.lines > 0 or last.who then begin{ t = out and when.to or when.t, to = when.to, exact = true } last.srt = when end
                last.who = out and (chat.by or "Gemini") or "Masih"
                if out then last.t = when.to end
                last.lines = { (s:gsub("^%[%u+%]%s*", "")) }
            elseif srt and s:match("^%d+$") and (all[i + 1] or ""):find("-->", 1, true) then -- the number of the next pair
                put{ lines = { l } }
            elseif last and block == last and (indent ~= "" or bullet or s:match("^%->") or srt) then
                local who, what, where, how = speaker(s)
                if who and not srt then
                    begin({ t = last.t, to = last.to, exact = last.exact }, who, what, where, how)
                else add(l) end
            else -- a heading or a list: it has no time
                if not block or block.t then put{ lines = {} } end
                last = nil
                add(l)
            end
        end
    end
    for _, b in ipairs(chat.blocks) do
        while #b.lines > 0 and b.lines[#b.lines]:match("^%s*$") do b.lines[#b.lines] = nil end
        while #b.lines > 0 and b.lines[1]:match("^%s*$") do table.remove(b.lines, 1) end
        b.text, b.lines, b.srt = table.concat(b.lines, "\n"), nil, nil
    end
    for i = #chat.blocks, 1, -1 do if chat.blocks[i].text == "" then table.remove(chat.blocks, i) end end
    local timed = false
    for _, b in ipairs(chat.blocks) do timed = timed or b.t ~= nil end
    local when = head:match("time: *([^\n]+)") or head:match("%d%d%d%d%-%d%d%-%d%d")
    local t = not timed and when and chat.blocks[1] and time(when:gsub("%s*%(.*$", ""), nil, zone)
    if t then -- no message has a time: the snapshot itself is one, written at this time
        local b = chat.blocks[1]
        b.t, b.to, b.exact, b.who = t.t, t.to, t.exact, chat.by
    end
    return chat
end

--- One file as a chat. nil: it is none (a table without a text, another page).
function T.read(name, text)
    text = text:gsub("^\239\187\191", "")
    local id = name:gsub("^.*[/\\]", "")
    local chat = { id = id, title = nil, follows = {}, blocks = {} }
    if id:lower():match("%.csv$") then chat = readCsv(chat, text) else chat = readText(chat, text) end
    if not chat then return nil end
    chat.title = chat.title or id:match("^(.*)%.snapshot") or id:gsub("%.%w+$", "")
    chat.number = id:match("^(%d%d%d%d+)%.snapshot")
    if chat.number and chat.title ~= chat.number then chat.title = chat.number .. "  " .. chat.title end
    for i, b in ipairs(chat.blocks) do
        b.id, b.n = chat.id, i
        if b.t and (not chat.first or b.t < chat.first) then chat.first = b.t end
        if b.t and (not chat.last or b.to > chat.last) then chat.last = b.to end
    end
    return chat
end

-- ------------------------------------------------------------------------------------------------ joining

local function earlier(a, b)
    if a.t ~= b.t then return a.t < b.t end
    if a.id ~= b.id then return a.id < b.id end
    return a.n < b.n
end

--- The same words at the same time in two files (a snapshot and its log word for word) are one message.
local function once(list)
    table.sort(list, earlier)
    local out, seen = {}, {}
    for _, m in ipairs(list) do
        local words = m.text:gsub("[%s%p]+", "")
        local before = #words > 0 and seen[words]
        if before and before.id ~= m.id and m.t - before.t <= 1 then
            before.also = before.also or {}
            before.also[#before.also + 1] = m
        else
            seen[words] = m
            m.also = nil
            out[#out + 1] = m
        end
    end
    return out
end

function T.join(chats, state)
    state = state or {}
    local numbers, followed = {}, {}
    for _, c in ipairs(chats) do if c.number then numbers[c.number] = c end end
    for _, c in ipairs(chats) do
        for _, f in ipairs(c.follows) do if numbers[f] then followed[f], followed[c.number or ""] = true, true end end
    end
    local line = { strands = {}, by = {}, untimed = {} }
    local tied, all = {}, {}
    for _, c in ipairs(chats) do
        local s = { chat = c, id = c.id, state = state[c.id] or (c.number and not c.joined and followed[c.number]) and "tied" or "loose", messages = {} }
        if state[c.id] then s.state = state[c.id] end
        line.by[c.id] = s
        if c.first then
            for _, b in ipairs(c.blocks) do
                if b.t then
                    s.messages[#s.messages + 1] = b
                    if s.state ~= "pruned" then all[#all + 1] = b end
                    if s.state == "tied" then tied[#tied + 1] = b end
                end
            end
            table.sort(s.messages, earlier)
            line.strands[#line.strands + 1] = s
        else
            line.untimed[#line.untimed + 1] = s
        end
    end
    table.sort(line.strands, function(a, b)
        if a.chat.first ~= b.chat.first then return a.chat.first < b.chat.first end
        return a.id < b.id
    end)
    table.sort(all, earlier)
    line.all, line.order = all, once(tied)
    return line
end

--- Runs of messages of at least two chats that all lie within some minutes. Only messages whose minute is known count.
function T.together(messages, minutes)
    minutes = minutes or T.TOGETHER
    local out, i = {}, 1
    while i <= #messages do
        local a, stop, chats, count = messages[i], i, {}, 0
        if a.exact then
            local till = max(a.to, a.t + minutes)
            for j = i, #messages do
                local m = messages[j]
                if m.t > till then break end
                if m.exact then
                    if not chats[m.id] then chats[m.id] = true count = count + 1 end
                    stop = j
                end
            end
        end
        if count > 1 then out[#out + 1] = { from = i, to = stop, chats = count } i = stop + 1 else i = i + 1 end
    end
    return out
end

function T.talk(line, stretches)
    local list, taken = {}, {}
    for _, s in ipairs(stretches) do
        local strand = line.by[s.chat]
        for i, b in ipairs(strand and strand.chat.blocks or {}) do
            if b.t and i >= min(s.from, s.to) and i <= max(s.from, s.to) and not taken[b] then
                taken[b] = true
                list[#list + 1] = b
            end
        end
    end
    return once(list)
end

local function oneLine(s) return (s:gsub("[\r\n]+", " ")) end

function T.write(messages, head)
    head = head or {}
    local out, ids, seen = {}, {}, {}
    for _, m in ipairs(messages) do
        local n = m.id:match("^(%d%d%d%d+)%.snapshot") or m.id
        if not seen[n] then seen[n] = true ids[#ids + 1] = '"' .. n .. '"' end
    end
    if head.number then out[1] = 'snapshot: "' .. head.number .. '"' end
    out[#out + 1] = "follows: [" .. table.concat(ids, ", ") .. "]"
    out[#out + 1] = "type: " .. T.JOINED .. "; all times below are UTC"
    if head.time then out[#out + 1] = "time: " .. head.time end
    out[#out + 1] = ""
    for _, m in ipairs(messages) do
        local day, hour = T.clock(m.t, 0)
        local when = m.exact and day .. " " .. hour or day
        if m.exact and m.to > m.t and m.to - m.t < 1440 then when = when .. "-" .. select(2, T.clock(m.to, 0)) end
        local who = m.who and WHO[m.who:lower()] and m.who
        local text = m.text:gsub("\n", "\n    ")
        if not who and m.who then text = m.who .. " | " .. text end
        out[#out + 1] = ("%s %s%s"):format(when, who and who .. " [" .. oneLine(m.chat or m.id):gsub("[%[%]:\"]", "") .. "]: " or "", text)
    end
    return table.concat(out, "\n") .. "\n"
end

function T.stateRead(text)
    local state = {}
    for word, id in (text or ""):gmatch("(%a+)\t([^\r\n]+)") do
        if word == "tied" or word == "loose" or word == "pruned" then state[id] = word end
    end
    return state
end

function T.stateWrite(state)
    local out = {}
    for id, word in pairs(state) do out[#out + 1] = word .. "\t" .. id end
    table.sort(out)
    return table.concat(out, "\n") .. "\n"
end

-- ------------------------------------------------------------------------------------------------ where it lies

local compiled = {}
local function formulas(text)
    if not compiled[text] then
        local made, why = Mathc.compile(Mathc.parse(text))
        if not made then return nil, why end
        compiled = { [text] = made } -- only the last one: the text changes with each key in the editor
    end
    return compiled[text]
end

--- One of the values for some inputs, computing nothing else.
local function value(made, name, given)
    local env = { values = given, errors = {} }
    local needs = made.needs or {}
    made.needs = needs
    if not needs[name] then
        local want, list = { [name] = true }, {}
        for i = #made.order, 1, -1 do
            local def = made.order[i]
            if want[def.name] then
                table.insert(list, 1, def)
                for _, dep in ipairs(def.deps) do want[dep] = true end
            end
        end
        needs[name] = list
    end
    for _, def in ipairs(needs[name]) do
        if given[def.name] == nil then
            local v, why = made.fns[def.name](env)
            if not v or v ~= v or v == math.huge or v == -math.huge then error({ text = def.name .. ": " .. tostring(why or "no number") }, 0) end
            given[def.name] = v
        end
    end
    if not given[name] then error({ text = name .. " is missing in the formulas" }, 0) end
    return given[name]
end

--- A lane for each strand and its side of the trunk. The law (of masih's physics, waiting for masih's yes): all detours together are the shortest, and
-- a strand inside another one lies nearer to the trunk, so that nothing crosses. Each goes to the side where its lane is nearer; equal: to the side
-- with fewer messages, so the trunk stays in the middle. Loose strands have one side, the outer one.
local function lanes(list, one)
    local byLength, count, weight = {}, 0, { [1] = 0, [-1] = 0 }
    for i, s in ipairs(list) do byLength[i] = s end
    table.sort(byLength, function(a, b)
        local la, lb = a.u2 - a.u1, b.u2 - b.u1
        if la ~= lb then return la < lb end
        return a.id < b.id
    end)
    for i, s in ipairs(byLength) do
        local lane = { [1] = 1, [-1] = 1 }
        for k = 1, i - 1 do
            local o = byLength[k]
            if o.u1 < s.u2 and s.u1 < o.u2 then lane[o.side] = max(lane[o.side], o.lane + 1) end
        end
        s.side = (one or lane[1] < lane[-1] or lane[1] == lane[-1] and weight[1] <= weight[-1]) and 1 or -1
        s.lane = lane[s.side]
        weight[s.side] = weight[s.side] + #s.messages
        count = max(count, s.lane)
    end
    return count
end

--- Where everything lies. `values`: other numbers for the inputs of the formulas. On a fault: nil, why.
function T.shape(line, values, text)
    local made, why = formulas(text or T.FORMULAS)
    if not made then return nil, why end
    local ok, out = pcall(function()
        local function at(name, given)
            for k, v in pairs(values or {}) do given[k] = v end
            local r = value(made, name, given)
            local a = value(made, "angle", given)
            return r * math.cos(a), r * math.sin(a), r
        end
        local loose, shown = 0, 0
        for _, s in ipairs(line.strands) do
            if s.state ~= "pruned" then shown = shown + 1 end
            if s.state == "loose" then loose = loose + 1 end
        end
        local open = shown > 0 and loose / shown or 0
        -- u of every message: from knot to knot
        local u, sum, before = {}, 0, nil
        for _, m in ipairs(line.all) do
            if before then
                local given = { silence = max(0, m.t - before) }
                for k, v in pairs(values or {}) do given[k] = v end
                if m.t > before then sum = sum + value(made, "step", given) else sum = sum + 0.35 end
            end
            before = m.t
            u[m] = sum
        end
        local whole = sum + 2 -- one step free before the first and after the last knot
        for m, v in pairs(u) do u[m] = (v + 1) / whole end

        local shape = { trunk = {}, strands = {}, open = open, inner = math.huge, outer = 0 }
        local function reach(r) shape.inner, shape.outer = min(shape.inner, r), max(shape.outer, r) end
        for f = 1, 5 do
            local points = {}
            for i = 0, 360 do
                local x, y, r = at("fibre", { u = i / 360, open = open, phase = f / 5 })
                points[#points + 1], points[#points + 2] = x, y
                reach(r)
            end
            shape.trunk[f] = points
        end
        local groups = { tied = {}, loose = {} }
        for _, s in ipairs(line.strands) do
            if s.state ~= "pruned" then
                local pad = 0.8 / whole
                local first, last = u[s.messages[1]], u[s.messages[#s.messages]]
                local e = { chat = s.chat, id = s.id, loose = s.state == "loose", messages = s.messages, u1 = max(0, first - pad), u2 = min(1, last + pad) }
                table.insert(groups[s.state], e)
                shape.strands[#shape.strands + 1] = e
            end
        end
        local many = { tied = lanes(groups.tied), loose = lanes(groups.loose, true) }
        for i, e in ipairs(shape.strands) do
            local n = e.loose and many.loose or many.tied
            local side, lane = e.side, (e.loose and e.lane - 1 or e.lane) / max(1, n)
            local function here(at_u)
                return at(e.loose and "loose" or "strand",
                    { u = at_u, v = (at_u - e.u1) / max(1e-9, e.u2 - e.u1), open = open, side = side, lane = lane, length = e.u2 - e.u1, phase = i * 0.618 % 1 })
            end
            e.points, e.knots = {}, {}
            local count = max(24, floor((e.u2 - e.u1) * 360))
            for k = 0, count do
                local x, y, r = here(e.u1 + (e.u2 - e.u1) * k / count)
                e.points[#e.points + 1], e.points[#e.points + 2] = x, y
                reach(r)
            end
            for _, m in ipairs(e.messages) do
                local x, y = here(u[m])
                e.knots[#e.knots + 1] = { x = x, y = y, message = m }
            end
            e.messages = nil
        end
        return shape
    end)
    if not ok then return nil, type(out) == "table" and out.text or tostring(out) end
    return out
end

--- What lies nearest to a point, not further than `reach`: { strand =, knot =, distance = } or nil. A knot wins over a line.
function T.hit(shape, x, y, reach)
    local best, found = reach * reach, nil
    for _, s in ipairs(shape.strands) do
        for _, k in ipairs(s.knots) do
            local d = (k.x - x) ^ 2 + (k.y - y) ^ 2
            if d <= best then best, found = d, { strand = s, knot = k } end
        end
    end
    if not found then
        for _, s in ipairs(shape.strands) do
            local p = s.points
            for i = 1, #p - 3, 2 do
                local dx, dy = p[i + 2] - p[i], p[i + 3] - p[i + 1]
                local l = dx * dx + dy * dy
                local f = l > 0 and max(0, min(1, ((x - p[i]) * dx + (y - p[i + 1]) * dy) / l)) or 0
                local d = (p[i] + f * dx - x) ^ 2 + (p[i + 1] + f * dy - y) ^ 2
                if d <= best then best, found = d, { strand = s } end
            end
        end
    end
    if found then found.distance = math.sqrt(best) end
    return found
end

-- ------------------------------------------------------------------------------------------------ the folder

T.STATE = "timeline.tsv" -- beside the snapshots

local function file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return text
end

--- Every chat of a folder and what was tied and pruned there. No folder: an empty list.
function T.load(dir)
    local chats, names = {}, {}
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if ok and lfs.attributes(dir, "mode") == "directory" then
        for name in lfs.dir(dir) do if T.isChat(name) then names[#names + 1] = name end end
    end
    table.sort(names)
    for _, name in ipairs(names) do
        local text = file(dir .. "/" .. name)
        chats[#chats + 1] = text and T.read(name, text) or nil
    end
    return chats, T.stateRead(file(dir .. "/" .. T.STATE))
end

function T.isChat(name)
    local low = name:lower()
    return low:sub(1, 1) ~= "." and (low:match("%.snapshot") or low:match("%.csv$") or low:match("%.srt$") or low:match("%.md$")) and true or false
end

function T.save(dir, state)
    local f, why = io.open(dir .. "/" .. T.STATE, "wb")
    if not f then return nil, why end
    f:write(T.stateWrite(state))
    f:close()
    return true
end

return T
