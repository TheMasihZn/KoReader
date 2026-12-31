-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[-- The table of icons (apps/kos/iconmeanings.lua). With Gemma's file also: does the nearest meaning find the icon of a translated word?
    luajit tools/corridor/iconmeanings_test.lua [gemma-3-1b-it-Q4_K_M.gguf] ]]
package.path = "frontend/?.lua;" .. package.path
local M = require("apps/kos/iconmeanings")
local n, failed = 0, 0
local function check(ok, what) n = n + 1 if not ok then failed = failed + 1 print("FAIL " .. what) end end
local seen = {}
for _, r in ipairs(M.rows()) do
    local f = io.open("resources/icons/mdlight/kos.menu." .. r.icon .. ".svg")
    check(f, r.text .. ": no icon " .. r.icon) if f then f:close() end
    check(not seen[r.text] or seen[r.text] == r.icon, r.text .. " stands for two icons: " .. r.icon .. " and " .. tostring(seen[r.text])) seen[r.text] = r.icon
    local v, len = M.unpack(r.packed), 0
    for _, x in ipairs(v or {}) do len = len + x * x end
    check(r.packed == "-" or v and math.abs(len - 1) < 0.05, r.text .. ": an embedding of length 1, " .. len)
end
for text, icon in pairs{ play = "play", Pause = "pause", ["latex source"] = "latexsource", parameters = "parameters", ["پخش"] = "play" } do
    check(M.exact(text) == icon, text .. " is " .. tostring(M.exact(text)))
end
-- the cell with all languages
local cell = "FA:پخش|اجرا,EN:play,IT:riproduci|suonare"
check(M.cell(M.values(cell)) == cell, "a cell and back")
check(M.word(cell, "fa") == "پخش" and M.word(cell, "it_IT") == "riproduci" and M.word(cell, "de") == "play" and M.word("") == nil, "a word in a language")
check(M.word("FA:پخش", "it") == "پخش" and M.word("riproduci") == "riproduci", "what there is")
check(#M.parse("mine,abspielen,,\nkos.app.x,EN:x,,") == 1, "own words without a language, programs are not searched")
-- every icon: one row, a word in each of the three languages, an address of its own
local f, icons, codes = io.open(M.FILE, "rb"), {}, {}
for line in f:read("*a"):gmatch("[^\n]+") do
    local r = M.fields(line)
    if r[1] ~= "icon" then
        check(not icons[r[1]], r[1] .. " has two rows") icons[r[1]] = true
        check(#r == 4 and r[4]:match("^U%+10%x%x%x%x$") and not codes[r[4]], r[1] .. ": address " .. tostring(r[4])) codes[r[4]] = true
        local have = {}
        for _, v in ipairs(M.values(r[2])) do have[v[1]] = #v[2] > 0 end
        check(have.FA and have.EN and have.IT, r[1] .. ": a word is missing in FA, EN or IT")
    end
end
f:close()
if arg[1] then
    local gemma = assert(require("apps/kos/gemmavectors").open(arg[1]))
    -- translations that are not in the table
    local words = { play = "abspielen jouer spielen reproducir", pause = "pausieren pausar", step = "étape schritt paso", parameters = "parameter paramètres parámetros", search = "suchen rechercher buscar",
        open = "öffnen ouvrir abrir", send = "senden envoyer enviar", light = "licht lumière luz", time = "zeit temps tiempo", help = "hilfe aide ayuda",
        document_auto_save = "speichern enregistrer guardar", delete = "supprimer löschen eliminar borrar", copy = "copier kopieren copiar", sound = "ton son sonido", folder = "dossier ordner carpeta",
        close = "schließen fermer cerrar", setting = "einstellungen paramètres ajustes", book = "buch livre libro", music = "musik musique música", language = "sprache langue idioma",
        night_mode = "nacht nuit noche", new = "neu nouveau nuevo", edit = "bearbeiten modifier editar" }
    local right, wrong, none = 0, 0, 0
    for icon, list in pairs(words) do
        for w in list:gmatch("%S+") do
            local row, d = M.nearest(M.rows(), M.vector(w, function(x) return gemma:word(x) end))
            if d < M.NEAR then none = none + 1 elseif row.icon == icon then right = right + 1 else wrong = wrong + 1 print(("  %s: %s (%s) %.2f"):format(w, row.icon, row.text, d)) end
        end
    end
    print(("translated words: %d right, %d without an answer, %d with another icon"):format(right, none, wrong))
    check(right >= 40 and wrong <= right / 8, "the limit")
end
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
