-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
-- luajit tests/kos/booktest.lua    the pure half of apps/kos/book.lua
package.path = "frontend/?.lua;" .. package.path
local Book = require("apps/kos/book")
local Header = require("apps/kos/recordheader")
local n = 0
local function check(ok, what) n = n + 1 assert(ok, what) end

local long = ("سلام "):rep(40)
local text = Header.assemble({ type = "book" }, "") .. Book.line("first\nsecond \"line\"", "fold", "2027-01-01T17:18Z") .. "\n" .. Book.line(long, "fold", "2027-01-01T17:19Z") .. "\n{\"did\":\"sa"
check(text:sub(1, 26) == "---record\ntype: book\n---\n{", "the head tools/book.py reads")
local words = Book.read(text)
check(#words == 2, "an unfinished line is passed over")
check(words[1].words == "first\nsecond \"line\"" and words[1].title == "first" and words[1].at == "2027-01-01T17:18Z" and words[1].result == "", "the words as they were")
check(words[2].words == long and #words[2].title < 90, "a long first line is cut in the title only")
local _s, broken = words[2].title:gsub("…$", ""):gsub("[\192-\255][\128-\191]*$", "")
check(broken == 0 or not words[2].title:find("[\192-\223]…"), "no letter is cut in two")
local page = Book.here(words, { { t = 1000, did = "change", path = "/sdcard/Q/a.music", program = "music" } }, "one ```\ntwo", function(t) return "T" .. t end)
check(page:find("> first\n> second", 1, true) and page:find("**T1000**", 1, true) and page:find("/sdcard/Q/a.music", 1, true) and page:find("\n````\none", 1, true), "the page")
check(page:find(long, 1, true) < page:find("> first", 1, true), "the newest first")
check(Book.here({}, {}, "", tostring):find("هنوز", 1, true), "an empty device")
print(n .. " checks, all right")
