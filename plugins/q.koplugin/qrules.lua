-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
Q rules that live in Q itself, so every node reads the same ones:

  Q/.q/policy.tsv   which channels may carry which paths (first matching line wins)
        <glob>\t<channels>
      channels: all | local | drive   (local = USB-C, Wi-Fi Direct/local hotspot, Bluetooth,
      NFC, QR, sound; never the internet). Default: build folders and APKs are local only.

  Q/nfc/tags.tsv    what happens when an NFC tag is scanned. A tag's UID never changes; its
      meaning is defined here, so it is the same on every node and can be changed in one place.
        <uid>\t<name>\t<action>\t<param>\t<node (optional)>
      A line with a node id applies only on that node and wins over a line without one.
      actions: sync (sync Q with the nodes near), state (show the Q state emoji), open (param = a
      path in Q), trigger (param = a trigger name), mailbox (read/write the Q state on the tag),
      pubkey (param = path of a public key in Q to write to / read from the tag).
      A UID can be copied, so a UID alone is a trigger, never a secret: actions that need trust
      (pubkey) check an HMAC written on the tag with the pairing secret (mesh, Kotlin side).

  NFC mailbox record (fits an NTAG213, 144 bytes):  Q1|<node>|<seq>|<state hex 8>|<t>
      A phone writes its latest Q state on the tag on every tap; the next phone sees at once
      whether it is behind and from which node to take the changes.

Pure Lua (5.1-5.4, LuaJIT); tested in tools/corridor/qrules_test.lua.
]]

local QRules = {}

QRules.CHANNELS = { all = true, ["local"] = true, drive = true }

QRules.DEFAULT_POLICY = table.concat({
    "# Q policy: <glob>\\t<channels>   channels: all | local | drive   (first match wins)",
    "# local = USB-C, Wi-Fi Direct / local hotspot, Bluetooth, NFC, QR, sound; never the internet",
    "builds/**\tlocal",
    "**/build/outputs/**\tlocal",
    "*.apk\tlocal",
    "*.aab\tlocal",
    "*.gguf\tlocal",
    "**\tall",
}, "\n"):gsub("\\t", "\t") .. "\n"

QRules.DEFAULT_TAGS = table.concat({
    "# Q NFC tags: <uid>\\t<name>\\t<action>\\t<param>\\t<node (optional)>",
    "# actions: sync | state | open <path> | trigger <name> | mailbox | pubkey <path>",
    "# Scan an unknown tag in Q > NFC to see its UID, then add a line here; every node gets it.",
    "# example (remove the #):",
    "# 04A1B2C3D4E5F6\tdesk\tsync\t",
    "# 04A1B2C3D4E5F7\tkeys\tpubkey\tssh/masih.pub",
}, "\n"):gsub("\\t", "\t") .. "\n"

--- One path segment against one glob segment (* any chars, ? one char).
local function segMatch(gseg, seg)
    local p = gseg:gsub("[%^%$%(%)%%%.%[%]%+%-]", "%%%0"):gsub("%*", ".*"):gsub("%?", ".")
    return seg:match("^" .. p .. "$") ~= nil
end

local function split(path)
    local out = {}
    for part in path:gmatch("[^/]+") do out[#out + 1] = part end
    return out
end

local function matchFrom(g, gi, r, ri)
    if gi > #g then return ri > #r end
    if g[gi] == "**" then
        for k = ri, #r + 1 do
            if matchFrom(g, gi + 1, r, k) then return true end
        end
        return false
    end
    if ri > #r or not segMatch(g[gi], r[ri]) then return false end
    return matchFrom(g, gi + 1, r, ri + 1)
end

--- Glob match on "/" paths: ** any folders (also none), * and ? within one name.
--- A glob without "/" matches the name in any folder ("*.apk" = every .apk).
local function globMatch(glob, rel)
    if not glob:find("/", 1, true) and glob ~= "**" then
        return segMatch(glob, rel:match("[^/]*$"))
    end
    return matchFrom(split(glob), 1, split(rel), 1)
end
QRules.globMatch = globMatch

--- policy.tsv text -> { { glob, channels }, ... } in file order; bad lines are skipped.
function QRules.parsePolicy(text)
    local rules = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        if not line:match("^%s*#") then
            local glob, ch = line:match("^([^\t]+)\t%s*(%S+)")
            if glob and QRules.CHANNELS[ch] then rules[#rules + 1] = { glob = glob, channels = ch } end
        end
    end
    return rules
end

--- Channels for a path: "all", "local" or "drive" (first matching rule; "all" when none).
function QRules.channelsFor(rules, rel)
    for _, r in ipairs(rules or {}) do
        if globMatch(r.glob, rel) then return r.channels end
    end
    return "all"
end

--- May this path go to Google Drive?
function QRules.toDrive(rules, rel)
    local ch = QRules.channelsFor(rules, rel)
    return ch == "all" or ch == "drive"
end

--- rclone exclude lines (one glob per line, for --exclude-from) for the local-only rules.
--- Only rules before the first catch-all are used, which keeps "first match wins" true in rclone.
function QRules.driveExcludes(rules)
    local out = { "# made by the Q plugin from Q/.q/policy.tsv: local-only paths never go to Drive" }
    for _, r in ipairs(rules or {}) do
        if r.glob == "**" then break end
        if r.channels == "local" then out[#out + 1] = r.glob end
    end
    return table.concat(out, "\n") .. "\n"
end

--- "04:a1:b2..." / "04 A1 B2" / "04a1b2" -> "04A1B2".
function QRules.normalizeUid(uid)
    return ((uid or ""):gsub("[^%x]", "")):upper()
end

--- tags.tsv text -> list of { uid, name, action, param, node }.
function QRules.parseTags(text)
    local tags = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        if not line:match("^%s*#") then
            local f = {}
            for field in (line .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = field end
            local uid = QRules.normalizeUid(f[1])
            if #uid >= 8 and f[3] and f[3] ~= "" then
                tags[#tags + 1] = { uid = uid, name = f[2] or "", action = f[3], param = f[4] or "",
                    node = (f[5] and f[5] ~= "") and f[5] or nil }
            end
        end
    end
    return tags
end

--- The tag line for a scanned UID on this node (node-specific line first), or nil.
function QRules.tagAction(tags, uid, node)
    uid = QRules.normalizeUid(uid)
    local generic
    for _, t in ipairs(tags or {}) do
        if t.uid == uid then
            if t.node and t.node == node then return t end
            if not t.node and not generic then generic = t end
        end
    end
    return generic
end

--- NFC mailbox record: "Q1|<node>|<seq>|<state8>|<t>".
function QRules.mailboxText(node, seq, state_hex, t)
    return ("Q1|%s|%d|%s|%d"):format((node or ""):gsub("|", "_"), tonumber(seq) or 0,
        (state_hex or ""):sub(1, 8), tonumber(t) or 0)
end

function QRules.parseMailbox(text)
    local node, seq, state, t = (text or ""):match("^Q1|([^|]*)|(%d+)|(%x*)|(%d+)$")
    if not node then return nil end
    return { node = node, seq = tonumber(seq), state = state, t = tonumber(t) }
end

--[[--
What a phone should do after reading a mailbox tag, given its own state hex and ledger seq:
  "same"   the tag holds this node's Q state: all one with whoever wrote it
  "behind" the writer had a newer revision: take changes from tag.node
  "ahead"  this node is newer: write its own record on the tag
]]
function QRules.mailboxVerdict(tag, my_state_hex, my_seq)
    if not tag then return "ahead" end
    if tag.state ~= "" and (my_state_hex or ""):sub(1, 8) == tag.state then return "same" end
    if (tag.seq or 0) > (tonumber(my_seq) or 0) then return "behind" end
    return "ahead"
end

return QRules
