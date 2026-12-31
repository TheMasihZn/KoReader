-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- The shared list of file types and what a tap does with it (apps/kos/filetypes, openfile, filehandlers).
package.path = "frontend/?.lua;" .. package.path
unpack = unpack or table.unpack
local dir = os.tmpname(); os.remove(dir); os.execute("mkdir -p " .. dir .. "/Q")
local function put(name, text) local f = assert(io.open(dir .. "/" .. name, "wb")); f:write(text); f:close(); return dir .. "/" .. name end
local function get(name) local f = io.open(dir .. "/" .. name, "rb"); local s = f and f:read("*a"); if f then f:close() end return s end

-- stand-ins for KOReader
local settings = { q_root = dir .. "/Q" }
G_reader_settings = { readSetting = function(_, k) return settings[k] end }
local clock = 100
os.time = function() clock = clock + 5; return clock end
local shown, started, opened = nil, nil, nil
local function mod(name, t) package.loaded[name] = t; return t end
mod("libs/libkoreader-lfs", {
    attributes = function(p, what)
        local kind
        if os.execute("test -d '" .. p .. "'") == true or os.execute("test -d '" .. p .. "'") == 0 then kind = "directory" end
        local f = not kind and io.open(p, "rb")
        if not f and not kind then return nil end
        local size = f and #f:read("*a") or 0
        if f then f:close() end
        if what then return kind or "file" end
        return { modification = clock, size = size }
    end,
    mkdir = function(p) os.execute("mkdir -p '" .. p .. "'") end,
})
mod("gettext", setmetatable({}, { __call = function(_, s) return s end }))
mod("logger", { err = print, warn = print })
mod("device", { isAndroid = function() return true end })
mod("ffi/util", { realpath = function(p) return p end })
mod("util", { getFileNameSuffix = function(f) return f:match("%.([^./]+)$") or "" end, makePath = function() end })
mod("ui/uimanager", { show = function(_, w) shown = w end, close = function() end })
local function widget(t) t.new = function(_, o) o.addWidget = function(s, w) s.extra = w end return o end return t end
mod("ui/widget/buttondialog", widget({}))
mod("ui/widget/checkbutton", widget({}))
mod("ui/widget/infomessage", widget({}))
local reads = { epub = true, zip = true, html = true }
local Registry = mod("document/documentregistry", {
    hasProvider = function(_, f) return reads[f:match("%.([^.]+)$")] or false end,
    getProviders = function(_, f) return reads[f:match("%.([^.]+)$")] and { {} } or nil end,
})
local fmutil = mod("apps/filemanager/filemanagerutil", { openFile = function(_, f) opened = f end })
local FM = mod("apps/filemanager/filemanager", { instance = { texteditor = { openFile = function(_, f) opened = "text:" .. f end } } })
local Programs = mod("apps/kos/claudeprograms", {
    list = function() return { { name = "viewer", label = "Viewer", project = "project:claude/viewer" } } end,
    screen = function(class, e) started = (e["zn.masih.apps.PROGRAM"] or e["zn.masih.apps.HOW"]) .. ":" .. e["zn.masih.apps.FILE"]; return true end,
})
local H = require("apps/kos/filehandlers")
local F = require("apps/kos/filetypes")
local ui = FM.instance
local function reset() shown, started, opened = nil, nil, nil end
local function button(text) for _, r in ipairs(shown.buttons) do if r[1].text == text then return r[1] end end end

-- the shipped list: every line is complete and the copy for the other programs is written
local shipped = F.parse(io.open("frontend/apps/kos/fileTypes.data.csv"):read("*a"))
local seen = {}
for _, t in ipairs(shipped) do
    assert(t.type ~= "" and t.title ~= "" and #t.open > 0, t.type)
    for _, e in ipairs(t.extensions) do assert(not seen[e], e); seen[e] = true end
end
assert(Registry:hasProvider("a.jar") and not Registry:hasProvider("a.xyz"))
assert(get("Q/.q/fileTypes.data.csv") == io.open("frontend/apps/kos/fileTypes.data.csv"):read("*a"))

-- a .jar: a tap runs it, anything else asks
local jar = put("my übung.jar", "PK\3\4")
reset(); H.tap(ui, jar); assert(started == "run:" .. dir .. "/my%20%C3%BCbung.jar", tostring(started)); assert(not shown)
reset(); fmutil.openFile(ui, jar); assert(shown and not started and button("Run in a sandbox"))
button("IntelliJ").callback(); assert(started:match("^ide:"))

-- a book is untouched, a listed text type goes to the editor
reset(); H.tap(ui, dir .. "/a.epub"); assert(opened == dir .. "/a.epub" and not shown)
reset(); H.tap(ui, put("a.py", "print(1)")); assert(opened == "text:" .. dir .. "/a.py")

-- an unknown type asks; "always" is remembered without a restart, and other lines stay
put("Q/fileTypes.data.csv", "extensions,type,title,open,like,about,mine\nabc def,,Mine,text,,,\"x,y\"\n")
local xyz = put("one.xyz", "hello")
reset(); H.tap(ui, xyz); assert(shown and shown.title:match("does not know"))
shown.extra.checked = true
button("One of my programs…").callback(); shown.buttons[1][1].callback()
assert(started == "project:claude/viewer:" .. xyz, started)
reset(); H.tap(ui, put("two.xyz", "")); assert(started == "project:claude/viewer:" .. dir .. "/two.xyz" and not shown)
assert(get("Q/fileTypes.data.csv"):find('abc def,,Mine,text,,,"x,y"', 1, true))
assert(Registry:hasProvider("three.xyz") and Registry:hasProvider("a.def"))

-- a new line by hand is enough
put("Q/fileTypes.data.csv", "extensions,type,open\nnew,brandnew,text\njar,,ide\n")
reset(); H.tap(ui, put("a.new", "")); assert(opened == "text:" .. dir .. "/a.new")
reset(); H.tap(ui, jar); assert(started:match("^ide:"))
-- a file that names its type in its header needs no known extension
reset(); H.tap(ui, put("odd.zzz", "---record\ntype: brandnew\n---\n")); assert(opened == "text:" .. dir .. "/odd.zzz" and not shown)
assert(require("apps/kos/recordheader").detectType("a.new") == "brandnew")

-- an app registered by a plugin and named in the list comes first, but only once
H:register{ id = "sheets", title = "Sheets", extensions = { "csv" }, open = function(f) opened = "sheets:" .. f end }
local csv = put("a.data.csv", "a,b")
reset(); H.tap(ui, csv); assert(opened == "sheets:" .. csv)
local n = 0
for _, c in ipairs((H:choices(csv, nil, true))) do if c.title == "Sheets" then n = n + 1 end end
assert(n == 1)
-- a type only a plugin claims, which the reader can read too: asks, as before
H:register{ id = "page", title = "Page", extensions = { "html" }, open = function() opened = "page" end }
reset(); H.tap(ui, dir .. "/a.html"); assert(shown and button("Page") and button("Open as a document"))
os.execute("rm -rf " .. dir)
print("file types ok")
