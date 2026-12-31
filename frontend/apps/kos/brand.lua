-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The name people read. UniOS is built on KOReader, whose texts say "KOReader" in some 200 places and 40 languages.
gettext passes every text through here, so all of them say UniOS, and KOReader's own translations keep working:

    Brand.text("Restart KOReader")  --> "Restart UniOS"
    Brand.text("KOReader")          --> "Explorer"   (the program itself: UniOS's file manager and reader)
    Brand.credit()                  --> who UniOS is by, in Persian and English (credit.tsv, the one place where it is written)

KOReader's name stays where it means KOReader: its licence and authors, its server, wiki and forum.
Only texts for people change. Folders, settings, package names and web addresses have no part in this.
--]]

local Brand = {
    system = "UniOS",
    program = "Explorer",
    -- a text with one of these is about KOReader, the project UniOS is built on
    KEEP = { "Affero GPL", "koreader.rocks", "KOReader server", "KOReader Wiki", "KOReader wiki", "MobileRead",
        "github.com/koreader" },
}

local find, gsub = string.find, string.gsub

function Brand.text(text)
    if type(text) ~= "string" or not find(text, "KOReader", 1, true) then return text end
    -- (untranslated texts are wrapped in direction marks when the interface is Persian or Arabic)
    if gsub(text, "\226\129[\166-\169]", "") == "KOReader" then return (gsub(text, "KOReader", Brand.program)) end
    for _, keep in ipairs(Brand.KEEP) do
        if find(text, keep, 1, true) then return text end
    end
    return (gsub(text, "KOReader", Brand.system))
end

function Brand.credit()
    if not Brand.credited then
        local c, f = {}, io.open("frontend/apps/kos/credit.tsv", "rb")
        for key, value in (f and f:read("*a") or ""):gmatch("([^\t\r\n]+)\t([^\r\n]+)") do c[key] = value end
        if f then f:close() end
        Brand.credited = c.name and c.nameFa .. "\n" .. c.roleFa .. "\n\n" .. c.name .. "\n" .. c.role or ""
    end
    return Brand.credited
end

return Brand
