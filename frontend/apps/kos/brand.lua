--[[--
The name people read. UniOS is built on KOReader, whose texts say "KOReader" in some 200 places and 40 languages.
gettext passes every text through here, so all of them say UniOS, and KOReader's own translations keep working:

    Brand.text("Restart KOReader")  --> "Restart UniOS"
    Brand.text("KOReader")          --> "Explorer"   (the program itself: UniOS's file manager and reader)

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

return Brand
