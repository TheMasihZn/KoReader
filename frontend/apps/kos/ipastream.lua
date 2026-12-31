-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
IpaStream: reads the always-on IPA layer and turns sounds into actions.

The launcher (koreaderapp voice/ipa/IpaStream.kt) appends every phone it hears to
Q/voice/ipa/<device>.stream, one JSON object per line (same format as claude/unified):

    {"epoch":1766246400000,"t":5021}          a run starts; indices restart at 0
    {"t":5400,"i":0,"p":["s","ɑ","l"]}         phones appended at index i
    {"t":5900,"r":[2,3],"p":["l","ɒ","m"]}     a revision: entries [2,3) heard better
    "|" in p: a short pause; "‖": he stopped speaking

IPA triggers live in Q/triggers.json with modality "ipa" (apps/kos/triggers.lua):

    { "modality": "ipa", "pattern": "s a l ɑ m", "do": "app:com.google.android.apps.bard" }

A pattern matches anywhere in continuous speech, not only after a pause, because this layer
never decides where a sentence starts. Length marks (ː) are ignored. Only appended phones
fire triggers, never revisions, so nothing runs twice. Pure parts are tested by
tools/corridor/ipastream_test.lua.
]]

local IpaStream = {}

IpaStream.KEEP = 256 -- phones kept for matching and live text

--- A new reader state.
function IpaStream.new()
    return { entries = {}, base = 0, offset = nil, run = 0 }
end

--- Phones of a line's "p" array.
local function phonesOf(line)
    local arr = line:match('"p"%s*:%s*%[(.-)%]%s*}%s*$') or line:match('"p"%s*:%s*%[(.-)%]')
    local out = {}
    if not arr then return out end
    for s in arr:gmatch('"([^"]*)"') do out[#out + 1] = s end
    return out
end

--- Applies one line. Returns the list of appended entries (phones and markers) or {}.
-- Bad lines are skipped, never fail.
function IpaStream.apply(st, line)
    if type(line) ~= "string" or not line:match("^%s*{") then return {} end
    if line:match('"epoch"%s*:') then
        st.entries, st.base, st.run = {}, 0, st.run + 1
        return {}
    end
    local from, to = line:match('"r"%s*:%s*%[%s*(%d+)%s*,%s*(%d+)%s*%]')
    if from then
        from, to = tonumber(from), tonumber(to)
        local p = phonesOf(line)
        -- replace [from,to) where it is still kept; older entries are gone already
        local new = {}
        for k = 1, from - st.base do new[#new + 1] = st.entries[k] end
        for _, s in ipairs(p) do new[#new + 1] = s end
        for k = to - st.base + 1, #st.entries do new[#new + 1] = st.entries[k] end
        if from >= st.base then st.entries = new end
        return {}
    end
    local i = tonumber(line:match('"i"%s*:%s*(%d+)'))
    if not i then return {} end
    local p = phonesOf(line)
    -- entries are appended in order; a line already applied (i too small) adds nothing
    local have = st.base + #st.entries
    local added = {}
    for k, s in ipairs(p) do
        if i + k - 1 >= have then
            st.entries[#st.entries + 1] = s
            added[#added + 1] = s
        end
    end
    while #st.entries > IpaStream.KEEP do
        table.remove(st.entries, 1)
        st.base = st.base + 1
    end
    return added
end

local function norm(s) return (tostring(s):gsub("ː", "")) end

--- Triggers whose pattern ends at one of the last `added` entries.
-- `triggers`: compiled triggers (Triggers.compile) of modality "ipa".
function IpaStream.match(triggers, entries, added)
    local fired = {}
    local n = #entries
    for _, t in ipairs(triggers) do
        local seq = t.seq or {}
        local m = #seq
        if m > 0 then
            for e = math.max(m, n - added + 1), n do
                local ok = true
                for k = 1, m do
                    if norm(entries[e - m + k]) ~= norm(seq[k]) then ok = false; break end
                end
                if ok then fired[#fired + 1] = t; break end
            end
        end
    end
    return fired
end

--- The live text of the current run: phones joined, pauses shown.
function IpaStream.text(st, max)
    local out = {}
    local from = math.max(1, #st.entries - (max or 60) + 1)
    for k = from, #st.entries do out[#out + 1] = st.entries[k] end
    return table.concat(out, " ")
end

---------------------------------------------------------------- runtime (KOReader)

IpaStream.state = IpaStream.new()

--- This phone's stream file: from the launcher (it knows the device name), else nil.
function IpaStream.path()
    if IpaStream._path ~= nil then return IpaStream._path or nil end
    local ok, VC = pcall(require, "apps/kos/voicecommands")
    local p = ok and VC.jniString and VC.jniString("ipaStreamFile") or nil
    IpaStream._path = (p and p ~= "") and p or false
    return IpaStream._path or nil
end

local function ipaTriggers(q_root)
    local ok, Triggers = pcall(require, "apps/kos/triggers")
    if not ok then return {} end
    local out = {}
    for _, t in ipairs(Triggers.stream(q_root).triggers) do
        if t.modality == "ipa" then out[#out + 1] = t end
    end
    return out
end

--- Reads what was appended since the last call and runs matching triggers.
-- Starts at the end of the file: what was said before is history, not commands.
function IpaStream.poll(q_root, path, st)
    st = st or IpaStream.state
    path = path or IpaStream.path()
    if not path then return 0 end
    local f = io.open(path, "rb")
    if not f then return 0 end
    local size = f:seek("end") or 0
    if st.offset == nil or size < st.offset then
        st.offset = size
        f:close()
        return 0
    end
    if size == st.offset then f:close(); return 0 end
    f:seek("set", st.offset)
    local chunk = f:read("*a") or ""
    f:close()
    -- only whole lines; a half-written last line waits for the next poll
    local last = chunk:match(".*()\n")
    if not last then return 0 end
    st.offset = st.offset + last
    local triggers = ipaTriggers(q_root)
    local count = 0
    for line in chunk:sub(1, last):gmatch("[^\n]+") do
        local added = IpaStream.apply(st, line)
        count = count + #added
        if #added > 0 and #triggers > 0 then
            for _, t in ipairs(IpaStream.match(triggers, st.entries, #added)) do
                local ok, VC = pcall(require, "apps/kos/voicecommands")
                if ok then pcall(VC.run, { ["do"] = t["do"], title = t.title }, "", {}) end
            end
        end
    end
    return count
end

--- What was said last, as phones joined, short pauses kept: between the last two long pauses, or with
-- `open` after the last one, when the person is still speaking.
function IpaStream.lastUtterance(st, open)
    local list, LONG = st.entries, "‖"
    local stop = #list
    if not open then
        while stop > 0 and list[stop] ~= LONG do stop = stop - 1 end
        stop = stop - 1
    elseif list[stop] == LONG then
        stop = stop - 1
    end
    local start = stop
    while start > 0 and list[start] ~= LONG do start = start - 1 end
    return table.concat(list, "", start + 1, math.max(start, stop))
end

return IpaStream
