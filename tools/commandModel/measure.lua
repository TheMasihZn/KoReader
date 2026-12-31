-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[
How many sentences a model turns into the right commands, by language.

    luajit tools/commandModel/measure.lua <request|compact>[+words] <server> <held.tsv>…

request = the long request for a general model, compact = the short one for our own. The model answers alone, unless "+words" is
added: then the known words (quiwords.lua) are tried first, as in UniOS. A line of a tsv: sentence<TAB>commands joined with "|", other right
answers after " OR ". The server is llama-server, for example http://127.0.0.1:8080.
]]
package.path = "frontend/?.lua;" .. package.path
local Q = require("apps/kos/qstate")
local QUI = require("apps/kos/qui")
local S = require("apps/kos/quisentence")

local files = {}
local fs = {
    read = function(p, o) return files[p] and files[p]:sub((o or 0) + 1) end,
    append = function(p, s) files[p] = (files[p] or "") .. s end,
    size = function(p) return files[p] and #files[p] end,
    mkdir = function() end,
    list = function() local o = {} for p in pairs(files) do o[#o + 1] = p:match("[^/]+$") end return o end,
}
local apps = {}
for l in io.lines("tools/commandModel/apps.tsv") do
    local id, title = l:match("^(.-)\t(.*)$")
    apps[id] = title
end
local qui = QUI.new{
    store = Q.open(fs, { dir = "/s", instance = "fold" }),
    references = function() return { "notes\tpanel\tNotes\nshopping\tpanel\tخرید\nplan\tq:Plans/plan.md\tPlan\n" } end,
    apps = function() return apps end,
}
assert(qui:script("snapshot\npanel open notes"))
assert(qui:script("delta shopping + نان\ndelta shopping + ماست\ndelta notes + one\ndelta notes + two\ndelta notes + three\ndelta shopping + a\ndelta shopping + b"))

-- by its letters; enough for four languages of which two are told apart by their common words
local GERMAN = "[äöüß]|der|die|das|und|ich|mach|bitte|auf|zeig|schließ|schreib|was|ist|zurück|nicht|rechts|links|lösche|nimm|unten"
local ITALIAN = "[àèìòù]|il|la|gli|e|apri|chiudi|metti|lista|della|nella|che|cosa|togli|scrivi|torna|annulla|a|per|mostrami|mi|di|le|un|una"
local function language(s)
    if s:find("[\216-\219]") then return "fa" end
    local padded, de, it = " " .. s:lower():gsub("[%.,!%?;:]", " ") .. " ", 0, 0
    for w in GERMAN:gmatch("[^|]+") do if padded:find(w:sub(1, 1) == "[" and "\195[\164\182\188\159]" or " " .. w .. " ") then de = de + 1 end end
    for w in ITALIAN:gmatch("[^|]+") do if padded:find(w:sub(1, 1) == "[" and "\195[\160\168\172\178\185]" or " " .. w .. " ") then it = it + 1 end end
    if de == 0 and it <= 1 and not (it == 1 and not padded:find(" a ")) then return "en" end
    return de >= it and de > 0 and "de" or it > 0 and "it" or "en"
end

local make, words, server = S[arg[1]:match("^%a+")], arg[1]:find("+words", 1, true), arg[2]
local sum, order, spent = {}, {}, 0
local body = os.tmpname()
for i = 3, #arg do
    for l in io.lines(arg[i]) do
        local sentence, want = l:match("^(.-)\t(.*)$")
        local lines, why, raw
        if words then lines, why = S.known(sentence, qui) end
        if not lines and why ~= "not" then
            local f = assert(io.open(body, "w"))
            f:write(Q.encode(assert(make(sentence, qui))))
            f:close()
            local p = io.popen(("curl -s -w '\\n%%{time_total}' -d @%s %s/v1/chat/completions"):format(body, server))
            local answer, seconds = p:read("*a"):match("^(.*)\n([%d%.]+)$")
            p:close()
            spent = spent + tonumber(seconds)
            raw = assert(Q.decode(answer)).choices[1].message.content
            lines, why = S.read(raw, qui, sentence)
        end
        local got, how = lines and table.concat(lines, "|") or "none", nil
        for right in (want .. " OR "):gmatch("(.-) OR ") do if right == got then how = "right" end end
        how = how or got == "none" and "silent" or "wrong"
        for _, group in ipairs({ arg[i]:match("[^/]+$"), language(sentence), "all" }) do
            if not sum[group] then sum[group] = { right = 0, silent = 0, wrong = 0, n = 0 } order[#order + 1] = group end
            sum[group][how], sum[group].n = sum[group][how] + 1, sum[group].n + 1
        end
        if how ~= "right" then print(how, sentence, "=> " .. got, "wanted " .. want, raw and "[" .. raw:gsub("\n", "|") .. "]" or "words") end
    end
end
os.remove(body)
table.sort(order)
for _, g in ipairs(order) do print(("%-20s %3d of %3d right, %2d silent, %2d wrong"):format(g, sum[g].right, sum[g].n, sum[g].silent, sum[g].wrong)) end
print(("%.2f s per sentence"):format(spent / sum.all.n))
