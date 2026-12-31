-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Reads a plain sentence (Persian, English, Italian, German) as QUI commands by its words, without a model.

It answers only when it can account for every word. One unknown word, and it says nothing: then the
model is asked (apps/kos/quisentence.lua). So it is quick and sure, and it does not guess.

    QuiWords.read("ترمینال رو سمت راست باز کن", names, snapshots, counts)  -> { "panel open terminal right" }

names: list of { id, title, list }, snapshots: list of names, counts: { [list id] = number of lines }.
To teach it a word, add it below, as VoiceCommands.normalize writes it: small letters, no accents (ö = o),
no half space, ي = ی, ك = ک.
]]
local normalize = require("apps/kos/voicecommands").normalize

local QuiWords = {}

local DIGITS = { ["۰"] = "0", ["۱"] = "1", ["۲"] = "2", ["۳"] = "3", ["۴"] = "4", ["۵"] = "5", ["۶"] = "6", ["۷"] = "7", ["۸"] = "8", ["۹"] = "9" }

-- normalize, and also: Persian digits as 0-9, no hamza on the last letter ("بقیهٔ" = "بقیه")
local function plain(s)
    s = normalize(s):gsub("ٔ", "")
    for from, to in pairs(DIGITS) do s = s:gsub(from, to) end
    return s
end

local function set(text)
    local out = {}
    for w in text:gmatch("%S+") do out[plain(w)] = true end
    return out
end

local WORDS = {
    open = set[[ open show start launch باز بازش بیار نشون نشان نشونم نشانم میخوام می‌خوام want see apri vedere vedi mostra avvia öffne öffnen zeig zeige starte ]],
    close = set[[ close hide ببند ببندش بستن chiudi nascondi schließe schließ schließen ]],
    add = set[[ add write append note اضافه بنویس aggiungi scrivi annota schreib schreibe notiere ergänze ]],
    put = set[[ put بذار بگذار metti lege stell stelle ]],
    remove = set[[ remove delete erase پاک حذف بردار togli rimuovi elimina cancella lösche entferne ]],
    list = set[[ read what whats what's چی چیه بخون نشون نشان نشونم نشانم show see vedere leggi cosa mostra lies zeig zeige was ]],
    undo = set[[ undo لغو برگردون برگردان annulla rückgängig ]],
    back = set[[ back برگرد برو torna indietro zurück ]],
    snapshot = set[[ snapshot اسنپشات اسنپ‌شات ]],
    save = set[[ save ذخیره salva speichere ]],
    moment = set[[ moment state لحظه وضعیت حالت momento stato zustand ]],
    last = set[[ last آخرین اخرین آخر اخر ultima ultimo l'ultima l'ultimo letzte letzten ]],
    thing = set[[ thing step command that change کار کارو کارم فرمان تغییر cosa passo comando schritt befehl قبل قبلی ]],
    sync = set[[ sync synchronize synchronise سینک همگام sincronizza synchronisiere synchronisieren ]],
    device = set[[ laptop phone tablet computer pc device devices other others all everything every changes
        لپتاپ لپ‌تاپ گوشی تبلت کامپیوتر دستگاه دستگاهها دستگاه‌ها دستگاههای دستگاه‌های بقیه دیگه دیگر همه
        portatile telefono dispositivi altri tutto geräte geräten handy ]],
    line = set[[ line item خط سطر مورد riga voce zeile ]],
    of_list = set[[ list lists لیست فهرست lista liste ]],
    join = set[[ and then و بعد e poi und dann ]],
    -- Words that change nothing here. Never put a "no" or a "not" among them.
    small = set[[ the a an my me of on in at to from into with side window panel app program please up it take make is go this could you i me for
        رو را به از در تو توی با روی سمت طرف پنجره پنجرهٔ برنامه برنامهٔ پنل صفحه لطفا یک یه یک‌ این من مال هست این کن بکن بگیر بده برو برید همین
        il lo la i gli le l' un uno una mio mia miei del della dello dei dalla dal alla allo al nella nel sulla sul in di da a con
        lato finestra pannello per favore c'è fai fammi mi
        der die das den dem ein eine einen mein meine meinen auf an am im in ins von vom zum zur mit bitte seite mir fenster mach hinzu ]],
    no = set[[ no not don't dont never نه نکن نبند نباید هیچوقت هیچ‌وقت non mai nicht kein keine nie ]],
}

local PLACES = {
    left = set[[ left چپ sinistra links ]],
    right = set[[ right راست destra rechts ]],
    bottom = set[[ bottom below پایین پائین sotto basso unten ]],
    float = set[[ float floating شناور fluttuante schwebend ]],
    tile = set[[ tile tiled کاشی affiancata gekachelt ]],
}

local NUMBERS = {
    set[[ first one اول یکم prima primo erste ersten ]], set[[ second two دوم دو seconda secondo zweite zweiten ]],
    set[[ third three سوم سه terza terzo dritte dritten ]], set[[ fourth four چهارم چهار quarta quarto vierte vierten ]],
    set[[ fifth five پنجم پنج quinta quinto fünfte fünften ]], set[[ sixth six ششم شش sesta sesto sechste sechsten ]],
    set[[ seventh seven هفتم هفت settima settimo siebte siebten ]], set[[ eighth eight هشتم هشت ottava ottavo achte achten ]],
    set[[ ninth nine نهم نه nona nono neunte neunten ]], set[[ tenth ten دهم ده decima decimo zehnte zehnten ]],
}

-- What people call the common programs and lists, besides their id and title.
local CALLED = {
    settings = "تنظیمات|تنظیم|impostazioni|einstellungen",
    files = "فایل|فایلها|فایل‌ها|پرونده‌ها|file|documenti|dateien",
    terminal = "ترمینال|terminale",
    history = "تاریخچه|cronologia|verlauf",
    dictionary = "دیکشنری|فرهنگ لغت|لغتنامه|dizionario|wörterbuch",
    wikipedia = "ویکی‌پدیا|ویکیپدیا",
    reminders = "reminder|یادآور|یادآورها|یادآوری|یادآوری‌ها|promemoria|erinnerungen",
    notes = "note|یادداشت|یادداشتها|یادداشت‌ها|یادداشت‌هام|یادداشتام|appunti|notizen",
    shopping = "groceries|خرید|خریدم|spesa|einkauf|einkaufsliste",
    search = "جستجو|جست‌وجو|cerca|ricerca|suche",
    favorites = "مورد علاقه‌ها|علاقه‌مندی‌ها|preferiti|favoriten",
    texteditor = "editor|text editor|ادیتور|ادیتور متن|ویرایشگر|ویرایشگر متن",
    snapshot = "",
    livestate = "استیت زنده|وضعیت زنده",
    updates = "به‌روزرسانی|به‌روزرسانی‌ها|آپدیت|آپدیت‌ها|aggiornamenti",
    icons = "آیکون|آیکون‌ها|icone",
    canvas = "بوم",
    themes = "تم|تم‌ها|temi",
}

local function number(word)
    local n = word:match("^%d%d?$")
    if n then return tonumber(n) end
    for i, words in ipairs(NUMBERS) do if words[word] then return i end end
end

--- The words of a sentence: { raw = as said, word = normalized }.
local function split(sentence)
    local out = {}
    for raw in sentence:gmatch("%S+") do
        local word = plain(raw)
        if word ~= "" then out[#out + 1] = { raw = raw, word = word } end
    end
    return out
end

--- Every way to say each name, as lists of words; longer ones first.
local function sayings(names)
    local out = {}
    for _, n in ipairs(names) do
        local ways = { n.id, n.title }
        for way in (CALLED[n.id] or ""):gmatch("[^|]+") do ways[#ways + 1] = way end
        for _, way in ipairs(ways) do
            local w = split(way)
            if #w > 0 then out[#out + 1] = { name = n, words = w } end
        end
    end
    table.sort(out, function(a, b)
        if #a.words ~= #b.words then return #a.words > #b.words end
        return a.name.id < b.name.id
    end)
    return out
end

--- Marks the names in the sentence: token.name, and token.skip for the rest of a longer name.
local function findNames(tokens, names)
    local ways = sayings(names)
    local i = 1
    while i <= #tokens do
        local step = 1
        for _, way in ipairs(ways) do
            local hit = i + #way.words - 1 <= #tokens
            for j = 1, hit and #way.words or 0 do
                if tokens[i + j - 1].word ~= way.words[j].word then hit = false break end
            end
            if hit then
                tokens[i].name = way.name
                for j = 1, #way.words - 1 do tokens[i + j].skip = true end
                step = #way.words
                break
            end
        end
        i = i + step
    end
end

local function placeOf(word)
    for place, words in pairs(PLACES) do if words[word] then return place end end
end

--- "<text> in the list <name>": the text is the one run of words that is left.
local function readAdd(tokens)
    local at, verb
    for i, t in ipairs(tokens) do
        if t.name and t.name.list then
            if at then return end
            at = i
        end
    end
    if not at then return end
    -- the verb: at the beginning, at the end (before "kon"), or beside the name
    local function isVerb(i)
        return tokens[i] and not tokens[i].name and (WORDS.add[tokens[i].word] or WORDS.put[tokens[i].word])
    end
    local last = #tokens
    while last > 1 and WORDS.small[tokens[last].word] do last = last - 1 end
    local after, before = at + 1, at - 1 -- past small words: "write it in the list <name>"
    local function small(i) return tokens[i] and (WORDS.small[tokens[i].word] or WORDS.of_list[tokens[i].word]) end
    while small(after) do after = after + 1 end
    while small(before) do before = before - 1 end
    for _, i in ipairs({ 1, last, after, before }) do
        if isVerb(i) then verb = i break end
    end
    if not verb then return end
    local runs, run = {}, nil
    for i, t in ipairs(tokens) do
        if i == at or i == verb then
            run = nil
        elseif not (t.skip and not run and i > at) then
            if not run then run = {}; runs[#runs + 1] = run end
            run[#run + 1] = i
        end
    end
    local text
    for _, r in ipairs(runs) do
        local from, to = r[1], r[#r]
        -- small words are only dropped where the run touches the verb or the name
        if from > 1 then while from <= to and small(from) do from = from + 1 end end
        if to < #tokens then while to >= from and small(to) do to = to - 1 end end
        local only_small = true
        for i = from, to do if not small(i) then only_small = false end end
        if not only_small then
            if text then return end
            text = {}
            for i = from, to do text[#text + 1] = tokens[i].raw end
        end
    end
    if not text then return end
    local said = table.concat(text, " ")
    said = said:match('^["“«](.+)["”»]$') or said:gsub("[%.:]$", "")
    return { ("delta %s + %s"):format(tokens[at].name.id, said) }
end

--- All commands but "add". Every word must be known.
local function readRest(tokens, snapshots, counts)
    local verbs, clauses = 0, { { names = {} } }
    local seen = {}
    local saved, digits, place
    for _, t in ipairs(tokens) do
        local w, clause = t.word, clauses[#clauses]
        if not t.skip then
            local snap
            for _, s in ipairs(snapshots) do if w == plain(s) then snap = s end end
            if t.name and not (WORDS.snapshot[w] and #tokens > 1) then
                clause.names[#clause.names + 1] = t.name
            elseif snap then
                if saved then return end
                saved = snap
            elseif placeOf(w) then
                if clause.place then return end
                clause.place = placeOf(w)
                place = true
            elseif WORDS.join[w] then
                if clause.verb and #clause.names > 0 then clauses[#clauses + 1] = { names = {} } end
            else
                local known = WORDS.small[w] or WORDS.of_list[w]
                for _, kind in ipairs({ "open", "close", "remove", "put" }) do
                    if WORDS[kind][w] then
                        if clause.verb then
                            if #clause.names == 0 then return end
                            clause = { names = {} }
                            clauses[#clauses + 1] = clause
                        end
                        clause.verb, verbs, known = kind, verbs + 1, true
                    end
                end
                for _, kind in ipairs({ "list", "undo", "back", "snapshot", "save", "moment", "last", "thing", "sync", "device", "line" }) do
                    if WORDS[kind][w] then seen[kind], known = true, true end
                end
                local n = number(w)
                if n and not (WORDS.small[w]) then
                    if digits then return end
                    digits, known = n, true
                end
                if not known then return end
            end
        end
    end
    local names = {}
    for _, c in ipairs(clauses) do for _, n in ipairs(c.names) do names[#names + 1] = n end end

    if #names == 0 then
        if place or digits then return end
        if verbs == 0 or (verbs == 1 and seen.save) then
            if saved and (seen.back or seen.snapshot) and not (seen.sync or seen.undo) then return { "back " .. saved } end
            if saved then return end
            if seen.sync and not (seen.undo or seen.back or seen.save or seen.snapshot) then return { "sync" } end
            if seen.device then return end
            if seen.undo or (seen.back and (seen.thing or #tokens <= 2)) then return { "back" } end
            if seen.snapshot or (seen.save and seen.moment) then return { "snapshot" } end
        end
        return
    end
    if saved or seen.undo or seen.back or seen.sync or seen.save or seen.device or seen.moment then return end

    -- take line n out of a list
    if #clauses == 1 and clauses[1].verb == "remove" then
        local n = names[1]
        if #names > 1 or not n.list or place then return end
        if seen.last and not digits then digits = counts[n.id] end
        if not digits or digits < 1 or not (seen.line or seen.last) then return end
        return { ("delta %s - %d"):format(n.id, digits) }
    end
    if digits or seen.line or seen.last or seen.thing then return end

    -- what is in the list?
    if #clauses == 1 and #names == 1 and names[1].list and seen.list and not place
        and (clauses[1].verb == nil or clauses[1].verb == "open") then
        return { "show " .. names[1].id }
    end
    if verbs == 0 and #names == 1 and (place or not seen.list) then clauses[1].verb = "open" end

    -- open and close; one verb can stand before or after several names
    local out = {}
    if #clauses == 2 and #clauses[2].names > 0 and not clauses[2].verb then clauses[2].verb = clauses[1].verb end
    for _, c in ipairs(clauses) do
        if #c.names == 0 and not c.verb and not c.place then
            c.empty = true
        elseif #c.names == 0 or not c.verb or c.verb == "remove" or (c.verb == "put" and not c.place)
            or (c.verb == "close" and c.place) then
            return
        end
        for _, n in ipairs(c.names) do
            out[#out + 1] = c.verb == "close" and "panel close " .. n.id
                or "panel open " .. n.id .. (c.place and " " .. c.place or "")
        end
    end
    return #out <= 4 and out or nil
end

--- The commands, or nil when a word is not understood. Second result: true for a sentence that says "not".
function QuiWords.read(sentence, names, snapshots, counts)
    local tokens = split(sentence)
    if #tokens == 0 then return nil end
    findNames(tokens, names)
    local added = readAdd(tokens)
    if added then return added end
    for _, t in ipairs(tokens) do if WORDS.no[t.word] and not t.name then return nil, true end end
    return readRest(tokens, snapshots, counts or {})
end

--- Is this number said in the sentence, as digits or as a word?
function QuiWords.says(sentence, n)
    for _, t in ipairs(split(sentence)) do if number(t.word) == n then return true end end
    return false
end

function QuiWords.saysLast(sentence)
    for _, t in ipairs(split(sentence)) do if WORDS.last[t.word] then return true end end
    return false
end

--- Is this text said in the sentence, word for word?
function QuiWords.contains(sentence, text)
    local function flat(s)
        local out = {}
        for _, t in ipairs(split(s)) do out[#out + 1] = t.word end
        return " " .. table.concat(out, " ") .. " "
    end
    return flat(sentence):find(flat(text), 1, true) ~= nil
end

return QuiWords
