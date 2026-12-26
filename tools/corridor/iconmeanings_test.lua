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
    check(not seen[r.text], r.text .. " is there twice") seen[r.text] = true
    local v, len = M.unpack(r.packed), 0
    for _, x in ipairs(v or {}) do len = len + x * x end
    check(v and math.abs(len - 1) < 0.05, r.text .. ": an embedding of length 1, " .. len)
end
for text, icon in pairs{ play = "play", Pause = "pause", ["latex source"] = "latexsource", parameters = "parameters", ["پخش"] = "play" } do
    check(M.exact(text) == icon, text .. " is " .. tostring(M.exact(text)))
end
if arg[1] then
    local gemma = assert(require("apps/kos/gemmavectors").open(arg[1]))
    -- translations that are not in the table
    local words = { play = "abspielen jouer riproduci", pause = "pausa pausieren", step = "passo étape schritt", parameters = "parametri parameter paramètres",
        search = "suchen rechercher cerca", open = "öffnen ouvrir apri", send = "senden envoyer invia", light = "luce licht", time = "tempo zeit", help = "aiuto hilfe",
        document_auto_save = "salva speichern enregistrer", delete = "supprimer löschen elimina", copy = "copia copier kopieren", sound = "suono ton", folder = "dossier ordner cartella" }
    local right, wrong, none = 0, 0, 0
    for icon, list in pairs(words) do
        for w in list:gmatch("%S+") do
            local row, d = M.nearest(M.rows(), M.vector(w, function(x) return gemma:word(x) end))
            if d < M.NEAR then none = none + 1 elseif row.icon == icon then right = right + 1 else wrong = wrong + 1 print(("  %s: %s (%s) %.2f"):format(w, row.icon, row.text, d)) end
        end
    end
    print(("translated words: %d right, %d without an answer, %d with another icon"):format(right, none, wrong))
    check(right >= 15 and wrong <= right / 4, "the limit")
end
print(n .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
