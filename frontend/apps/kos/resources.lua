-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Which variant of a layout, text or picture fits here and now, the way Android picks resources.

    local Resources = require("apps/kos/resources")
    local columns = Resources.pick({
        { 1 },                                          -- no conditions: the default
        { 2, width = "medium" },
        { 3, width = "expanded" },
        { 2, width = "expanded", height = "compact" },
        { 1, lang = "fa", dpi = "high" },
    }, window.config)

Every app window has `window.config`, made for the size of its own content (not of the screen) each time it is
built, so a docked window gets the narrow variant on a wide screen. Its fields:

    width        compact < 600 dp ≤ medium < 840 dp ≤ expanded
    height       compact < 480 dp ≤ medium < 900 dp ≤ expanded
    orientation  landscape | portrait
    dpi          low < 200 ≤ medium < 320 ≤ high
    lang, region from KOReader's language: "fa_IR" → "fa", "IR"
    direction    rtl | ltr
    w_dp, h_dp   the numbers

A variant fits when all its conditions hold. Of several, the one that names the most important condition wins:
language, region, direction, width, height, orientation, dpi, in that order.
]]

local Resources = {}

Resources.ORDER = { "lang", "region", "direction", "width", "height", "orientation", "dpi" }

local RTL = { ar = true, fa = true, he = true, ur = true, ckb = true, ps = true }

local function class(v, a, b, names)
    return v < a and names[1] or v < b and names[2] or names[3]
end

--- Pure: the configuration for a space of w_dp x h_dp.
function Resources.describe(w_dp, h_dp, dpi, language)
    local lang, region = tostring(language or "en"):match("^(%a+)[_-]?(%a*)")
    lang = (lang or "en"):lower()
    if lang == "c" then lang = "en" end
    return {
        w_dp = w_dp, h_dp = h_dp,
        width = class(w_dp, 600, 840, { "compact", "medium", "expanded" }),
        height = class(h_dp, 480, 900, { "compact", "medium", "expanded" }),
        orientation = w_dp >= h_dp and "landscape" or "portrait",
        dpi = class(dpi or 160, 200, 320, { "low", "medium", "high" }),
        lang = lang, region = region ~= "" and region and region:upper() or nil,
        direction = RTL[lang] and "rtl" or "ltr",
    }
end

--- Pure: the value of the variant that fits `config` best, or nil.
function Resources.pick(variants, config)
    local left = {}
    for _, v in ipairs(variants) do
        local fits = true
        for _, axis in ipairs(Resources.ORDER) do
            if v[axis] ~= nil and v[axis] ~= config[axis] then fits = false break end
        end
        if fits then left[#left + 1] = v end
    end
    for _, axis in ipairs(Resources.ORDER) do
        local named = {}
        for _, v in ipairs(left) do if v[axis] ~= nil then named[#named + 1] = v end end
        if #named > 0 then left = named end
    end
    return left[1] and left[1][1]
end

local function language()
    return G_reader_settings and G_reader_settings:readSetting("language") or "en"
end

--- The configuration for a space of w x h pixels on this device.
function Resources.config(w, h)
    local Screen = require("device").screen
    local dp = Screen:scaleBySize(100) / 100
    return Resources.describe(math.floor(w / dp), math.floor(h / dp), Screen:getDPI(), language())
end

--- Changes whenever something other than a window's own size asks for building its content again.
function Resources.key()
    local Screen = require("device").screen
    return table.concat({ Screen:getDPI(), Screen:scaleBySize(100), require("apps/kos/ui/quantum").padding(), language() }, "/")
end

return Resources
