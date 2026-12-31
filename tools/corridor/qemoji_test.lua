-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Checks for Q emoji (qemoji.lua, emoji256.tsv) and QTree.contentText / stateHash / oneness.
Run by tools/corridor/test.lua:  dofile("tools/corridor/qemoji_test.lua")(check)
The same vectors are checked on the Kotlin side in keyscan's QEmojiTest.
]]
return function(check)
    local QEmoji = dofile("plugins/q.koplugin/qemoji.lua")
    local QTree = dofile("plugins/q.koplugin/qtree.lua")
    local f = assert(io.open("plugins/q.koplugin/emoji256.tsv", "rb"))
    local list = QEmoji.parse(f:read("*a"))
    f:close()

    check(#list == 256, "emoji list has 256 entries: " .. #list)
    local seen = { emoji = {}, en = {}, fa = {} }
    local dup = nil
    for _, e in ipairs(list) do
        for k in pairs(seen) do
            if seen[k][e[k]] then dup = k .. " " .. e[k] end
            seen[k][e[k]] = true
        end
    end
    check(dup == nil, "emoji and both name columns are unique: " .. tostring(dup))

    -- byte i picks entry i (same vector as QEmojiTest.kt)
    local e = QEmoji.fromHex(list, "00ff0102", 4)
    check(e and e[1].en == "dog" and e[2].en == "shell" and e[3].en == "cat" and e[4].en == "mouse",
        "00ff0102 -> dog shell cat mouse")
    check(QEmoji.emojiText(e) == "🐶🐚🐱🐭", "emoji text")
    check(QEmoji.names(e, "fa") == "سگ، صدف، گربه، موش", "Persian names")
    check(QEmoji.label(e, "en") == "🐶🐚🐱🐭 (dog, shell, cat, mouse)", "label")
    check(QEmoji.fromHex(list, "00ff", 4) == nil, "too short a hash gives nil")
    check(#QEmoji.fromHex(list, "abcdef0123", 3) == 3, "node emoji: 3")

    -- heard back by STT: longest name wins ("سیب‌زمینی" is not "سیب" + "زمین")
    local heard = QEmoji.heard(list, "من میگم سیب‌زمینی و بعد گربه")
    check(#heard == 2 and heard[1].en == "potato" and heard[2].en == "cat", "heard: potato, cat")
    heard = QEmoji.heard(list, "dog, shell, cat, mouse")
    check(QEmoji.same(heard, e), "names said aloud confirm the same emoji")
    check(not QEmoji.same(QEmoji.heard(list, "dog shell cat"), e), "three of four is not the same")

    -- Q state: content only, not mtime
    local md5ish = function(s) -- stand-in hash for the test: hex of a simple checksum, 16 bytes
        local h = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
        for i = 1, #s do
            local k = (i - 1) % 16 + 1
            h[k] = (h[k] * 31 + s:byte(i) + i) % 256
        end
        local out = {}
        for i = 1, 16 do out[i] = ("%02x"):format(h[i]) end
        return table.concat(out)
    end
    local a = { ["books/x.pdf"] = { md5 = "aa", size = 1, mtime = 100 }, ["settings/shared/home.lua"] = { md5 = "bb", size = 2, mtime = 5 } }
    local b = { ["books/x.pdf"] = { md5 = "aa", size = 1, mtime = 999 }, ["settings/shared/home.lua"] = { md5 = "bb", size = 2, mtime = 7 } }
    local c = { ["books/x.pdf"] = { md5 = "aa", size = 1, mtime = 100 }, ["settings/shared/home.lua"] = { md5 = "cc", size = 2, mtime = 5 } }
    check(QTree.contentText(a) == "aa\tbooks/x.pdf\nbb\tsettings/shared/home.lua\n", "content text: md5 and path, sorted")
    check(QTree.stateHash(a, md5ish) == QTree.stateHash(b, md5ish), "different mtimes, same state")
    check(QTree.stateHash(a, md5ish) ~= QTree.stateHash(c, md5ish), "a changed layout file changes the state")

    local sa, sb = { ['phone.qset'] = '11', ['pc.qset'] = '22' }, { ['phone.qset'] = '11', ['pc.qset'] = '23' }
    check(QTree.stateHash(a, md5ish, sa) ~= QTree.stateHash(b, md5ish, sb), 'a different settings journal changes the state')
    check(QTree.stateHash(a, md5ish, sa) == QTree.stateHash(b, md5ish, sa), 'same files and same settings: same state')
    local st = { phone = QTree.stateHash(a, md5ish, sa), pc = QTree.stateHash(b, md5ish, sb) }
    check(not QTree.oneness({ phone = a, pc = b }, md5ish, st).one, 'state.txt with other settings: not one')

    local o = QTree.oneness({ phone = a, pc = b }, md5ish)
    check(o.one and o.groups == 1 and #o.ids == 2, "two equal nodes are one")
    o = QTree.oneness({ phone = a, pc = b, tablet = c }, md5ish)
    check(not o.one and o.groups == 2, "a third node with another layout: not one, 2 states")
    o = QTree.oneness({ phone = a }, md5ish)
    check(not o.one and o.groups == 1, "a single node is not 'all one'")
end
